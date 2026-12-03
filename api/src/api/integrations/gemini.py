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
from typing import Any, Protocol

from google import genai
from google.genai import types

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


class GeminiClueClient:
    """Thin async wrapper around one Gemini image-understanding call."""

    def __init__(
        self,
        *,
        api_key: str,
        model: str,
        timeout_seconds: float,
        sdk_client: Any | None = None,
    ) -> None:
        self._model = model
        self._timeout_seconds = timeout_seconds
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
        """Ask Gemini for validated clues, translating every failure into ``ai_error``."""
        try:
            async with asyncio.timeout(self._timeout_seconds):
                response = await self._client.aio.models.generate_content(
                    model=self._model,
                    contents=[
                        types.Part.from_bytes(data=image_bytes, mime_type=mime_type),
                        USER_PROMPT,
                    ],
                    config=types.GenerateContentConfig(
                        system_instruction=SYSTEM_INSTRUCTION,
                        response_mime_type="application/json",
                        response_schema=ImageClues,
                        max_output_tokens=1024,
                    ),
                )
            return self._parse_response(response)
        except TimeoutError as exc:
            logger.warning("Gemini image analysis timed out")
            raise _ai_error() from exc
        except AppError:
            raise
        except Exception as exc:
            # Do not log response bodies, prompts, image bytes, keys, or provider messages.
            logger.warning("Gemini image analysis failed type=%s", type(exc).__name__)
            raise _ai_error() from exc

    async def aclose(self) -> None:
        """Close the SDK's async transports when the application shuts down."""
        await self._client.aio.aclose()
