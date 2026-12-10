
"""Gemini image-clue client.

Verified against the current Google Gen AI Python SDK (``google-genai``) and Gemini API docs on
2026-12-01:

- The maintained SDK is ``google-genai``; its async surface is ``client.aio.models``.
- Inline image bytes are sent with ``types.Part.from_bytes(data=..., mime_type=...)``.
- Structured output uses ``response_mime_type="application/json"`` and a Pydantic
  ``response_schema``; the SDK exposes the parsed object as ``response.parsed``.
- ``gemini-3.5-flash-lite`` is image-capable, supports structured output, and is the low-cost choice
  for this academic MVP. The model is configurable through ``AI_MODEL``.

This client only extracts clues. It never invents addresses, coordinates, hours, ratings, or place
identifiers, and it does not decide the final identification outcome.
"""

import asyncio
import json
import logging
import random
from typing import Any, Protocol

import httpx
from google import genai
from google.genai import types
from google.genai.errors import APIError
from pydantic import ValidationError

from api.core.errors import AppError
from api.schemas.identify import ImageClues

logger = logging.getLogger(__name__)

AI_ERROR_MESSAGE = (
    "Photo identification is temporarily unavailable. Please try again."
)

SYSTEM_INSTRUCTION = """You extract identifying clues from a photo of a place in Tagaytay City.
Use only what is visibly supported by the image. Do not guess a business name when the image does
not show one; return null instead. Do not provide addresses, coordinates, opening hours, ratings,
or any place facts. Keep lists short and relevant. If the image is ambiguous, use null, empty lists,
or the unknown place type."""

USER_PROMPT = (
    "Inspect this image and extract search clues that could help find the real place listing. "
    "Prefer a clearly visible business name, then readable signage and a general place type."
)

MAX_ATTEMPTS = 3
BASE_RETRY_DELAY_SECONDS = 1.0
MAX_RETRY_DELAY_SECONDS = 4.0
RETRY_JITTER_RATIO = 0.25
RETRYABLE_STATUS_CODES = frozenset({500, 502, 503, 504})
_RETRYABLE_TRANSPORT_ERRORS = (
    httpx.TimeoutException,
    httpx.NetworkError,
    httpx.RemoteProtocolError,
)


class ClueExtractionClient(Protocol):
    """The replaceable capability the Identify service needs."""

    async def extract_clues(
        self, *, image_bytes: bytes, mime_type: str
    ) -> ImageClues: ...


def _ai_error() -> AppError:
    return AppError(
        code="ai_error",
        message=AI_ERROR_MESSAGE,
        status_code=502,
    )


def _is_retryable_exception(exc: Exception) -> bool:
    """Return True only for transient server-side HTTP or transport failures."""
    if isinstance(exc, APIError):
        return exc.code in RETRYABLE_STATUS_CODES
    return isinstance(exc, _RETRYABLE_TRANSPORT_ERRORS)


def _compute_retry_delay(
    retry_index: int,
    *,
    base_delay_seconds: float,
    max_delay_seconds: float,
) -> float:
    """Compute bounded exponential backoff with small positive jitter."""
    if base_delay_seconds <= 0 or max_delay_seconds <= 0:
        return 0.0
    exponential = min(max_delay_seconds, base_delay_seconds * (2**retry_index))
    jitter = random.uniform(0.0, exponential * RETRY_JITTER_RATIO)
    return min(max_delay_seconds, exponential + jitter)


def _api_error_category(status_code: int | None) -> str:
    if status_code is not None and 500 <= status_code < 600:
        return "server_error"
    if status_code is not None and 400 <= status_code < 500:
        return "client_error"
    return "api_error"


def _log_retry(
    exc: Exception,
    *,
    attempt: int,
    max_attempts: int,
    delay_seconds: float,
) -> None:
    if isinstance(exc, APIError):
        logger.warning(
            "Gemini transient failure category=%s status=%s attempt=%d/%d retrying_in=%.2fs",
            _api_error_category(exc.code),
            exc.code,
            attempt,
            max_attempts,
            delay_seconds,
        )
    else:
        logger.warning(
            "Gemini transient failure category=transport_error type=%s attempt=%d/%d retrying_in=%.2fs",
            type(exc).__name__,
            attempt,
            max_attempts,
            delay_seconds,
        )


def _log_budget_exhausted(
    exc: Exception,
    *,
    attempt: int,
    max_attempts: int,
    remaining_seconds: float,
) -> None:
    if isinstance(exc, APIError):
        logger.warning(
            "Gemini retry skipped due to deadline budget category=%s status=%s attempt=%d/%d remaining=%.2fs",
            _api_error_category(exc.code),
            exc.code,
            attempt,
            max_attempts,
            max(0.0, remaining_seconds),
        )
    else:
        logger.warning(
            "Gemini retry skipped due to deadline budget category=transport_error type=%s attempt=%d/%d remaining=%.2fs",
            type(exc).__name__,
            attempt,
            max_attempts,
            max(0.0, remaining_seconds),
        )


def _log_final_failure(exc: Exception, *, attempts_made: int) -> None:
    """Log failure category and HTTP status without exposing provider payloads or secrets."""
    if isinstance(exc, APIError):
        logger.error(
            "Gemini image analysis failed category=%s status=%s type=%s attempts=%d",
            _api_error_category(exc.code),
            exc.code,
            type(exc).__name__,
            attempts_made,
        )
    elif isinstance(exc, httpx.HTTPError):
        logger.error(
            "Gemini image analysis failed category=transport_error type=%s attempts=%d",
            type(exc).__name__,
            attempts_made,
        )
    elif isinstance(exc, (ValueError, ValidationError)):
        logger.error(
            "Gemini image analysis failed category=response_parse_error type=%s attempts=%d",
            type(exc).__name__,
            attempts_made,
        )
    else:
        logger.error(
            "Gemini image analysis failed category=unexpected_error type=%s attempts=%d",
            type(exc).__name__,
            attempts_made,
        )


class GeminiClueClient:
    """Thin async wrapper around Gemini image understanding."""

    def __init__(
        self,
        *,
        api_key: str,
        model: str,
        timeout_seconds: float,
        sdk_client: Any | None = None,
        max_attempts: int = MAX_ATTEMPTS,
        base_retry_delay_seconds: float = BASE_RETRY_DELAY_SECONDS,
        max_retry_delay_seconds: float = MAX_RETRY_DELAY_SECONDS,
    ) -> None:
        if max_attempts < 1:
            raise ValueError("max_attempts must be at least 1")
        if base_retry_delay_seconds < 0:
            raise ValueError("base_retry_delay_seconds must be non-negative")
        if max_retry_delay_seconds < 0:
            raise ValueError("max_retry_delay_seconds must be non-negative")

        self._model = model
        self._timeout_seconds = timeout_seconds
        self._max_attempts = max_attempts
        self._base_retry_delay_seconds = base_retry_delay_seconds
        self._max_retry_delay_seconds = max_retry_delay_seconds
        self._client = sdk_client or genai.Client(api_key=api_key)

    def _parse_response(self, response: Any) -> ImageClues:
        parsed = getattr(response, "parsed", None)
        if isinstance(parsed, ImageClues):
            return parsed
        if isinstance(parsed, dict):
            return ImageClues.model_validate(parsed)
        if parsed is not None:
            return ImageClues.model_validate(parsed.model_dump())

        text = getattr(response, "text", None)
        if not text:
            raise ValueError("Gemini returned no structured output")
        return ImageClues.model_validate(json.loads(text))

    async def extract_clues(
        self, *, image_bytes: bytes, mime_type: str
    ) -> ImageClues:
        """Extract clues, retrying bounded transient Gemini failures within the timeout."""
        contents = [
            types.Part.from_bytes(
                data=image_bytes,
                mime_type=mime_type,
            ),
            USER_PROMPT,
        ]
        config = types.GenerateContentConfig(
            system_instruction=SYSTEM_INSTRUCTION,
            response_mime_type="application/json",
            response_schema=ImageClues,
            max_output_tokens=1024,
        )

        loop = asyncio.get_running_loop()
        deadline = loop.time() + self._timeout_seconds
        attempts_made = 0
        response: Any = None

        try:
            async with asyncio.timeout(self._timeout_seconds):
                for attempt in range(self._max_attempts):
                    attempts_made = attempt + 1
                    try:
                        response = await self._client.aio.models.generate_content(
                            model=self._model,
                            contents=contents,
                            config=config,
                        )
                        break

                    except Exception as exc:
                        is_last_attempt = attempt >= self._max_attempts - 1
                        if is_last_attempt or not _is_retryable_exception(exc):
                            raise

                        delay = _compute_retry_delay(
                            attempt,
                            base_delay_seconds=self._base_retry_delay_seconds,
                            max_delay_seconds=self._max_retry_delay_seconds,
                        )
                        remaining = deadline - loop.time()
                        if remaining <= 0 or delay >= remaining:
                            _log_budget_exhausted(
                                exc,
                                attempt=attempts_made,
                                max_attempts=self._max_attempts,
                                remaining_seconds=remaining,
                            )
                            raise

                        _log_retry(
                            exc,
                            attempt=attempts_made,
                            max_attempts=self._max_attempts,
                            delay_seconds=delay,
                        )
                        await asyncio.sleep(delay)

            return self._parse_response(response)

        except TimeoutError as exc:
            logger.warning(
                "Gemini image analysis timed out timeout=%.2fs attempts=%d",
                self._timeout_seconds,
                attempts_made,
            )
            raise _ai_error() from exc
        except AppError:
            raise
        except Exception as exc:
            _log_final_failure(exc, attempts_made=attempts_made)
            raise _ai_error() from exc

    async def aclose(self) -> None:
        """Close the SDK's async transports when the application shuts down."""
        await self._client.aio.aclose()
