"""Offline tests for the Gemini clue client using a fake SDK surface."""

import asyncio
import logging
import time
from types import SimpleNamespace
from typing import Any

import httpx
import pytest
from google.genai.errors import ClientError, ServerError

from api.core.errors import AppError
from api.integrations.gemini import (
    AI_ERROR_MESSAGE,
    MAX_ATTEMPTS,
    GeminiClueClient,
    _compute_retry_delay,
)
from api.schemas.identify import ImageClues, PlaceType


def _server_error(
    code: int = 503,
    *,
    message: str = "This model is currently experiencing high demand.",
    status: str = "UNAVAILABLE",
) -> ServerError:
    return ServerError(
        code,
        {"error": {"code": code, "message": message, "status": status}},
    )


def _client_error(
    code: int = 400,
    *,
    message: str = "Request contains an invalid argument.",
    status: str = "INVALID_ARGUMENT",
) -> ClientError:
    return ClientError(
        code,
        {"error": {"code": code, "message": message, "status": status}},
    )


class FakeModels:
    def __init__(self, response: Any) -> None:
        self.response = response
        self.calls: list[dict[str, Any]] = []

    async def generate_content(self, **kwargs: Any) -> Any:
        self.calls.append(kwargs)
        outcome = self.response
        if callable(outcome):
            result = outcome(len(self.calls))
            if asyncio.iscoroutine(result):
                result = await result
            if isinstance(result, BaseException):
                raise result
            return result
        if isinstance(outcome, list):
            index = min(len(self.calls) - 1, len(outcome) - 1)
            item = outcome[index]
            if isinstance(item, BaseException):
                raise item
            return item
        if isinstance(outcome, BaseException):
            raise outcome
        return outcome


class FakeAio:
    def __init__(self, models: FakeModels) -> None:
        self.models = models
        self.closed = False

    async def aclose(self) -> None:
        self.closed = True


class FakeSdk:
    def __init__(self, response: Any) -> None:
        self.models = FakeModels(response)
        self.aio = FakeAio(self.models)


def _client(
    response: Any,
    *,
    timeout_seconds: float = 1.0,
    max_attempts: int = MAX_ATTEMPTS,
    base_retry_delay_seconds: float = 0.001,
    max_retry_delay_seconds: float = 0.01,
) -> tuple[GeminiClueClient, FakeSdk]:
    sdk = FakeSdk(response)
    client = GeminiClueClient(
        api_key="unused-test-key",
        model="test-model",
        timeout_seconds=timeout_seconds,
        sdk_client=sdk,
        max_attempts=max_attempts,
        base_retry_delay_seconds=base_retry_delay_seconds,
        max_retry_delay_seconds=max_retry_delay_seconds,
    )
    return client, sdk


def _run(client: GeminiClueClient) -> ImageClues:
    return asyncio.run(
        client.extract_clues(
            image_bytes=b"fake-image-bytes",
            mime_type="image/png",
        )
    )


def test_valid_structured_response_is_validated() -> None:
    client, sdk = _client(
        SimpleNamespace(
            parsed={
                "visible_name": "Example Cafe",
                "visible_text": ["Example Cafe"],
                "place_type": "cafe",
                "visual_clues": ["green awning"],
                "landmark_clues": [],
                "search_keywords": ["Example Cafe", "coffee"],
            }
        )
    )

    clues = _run(client)

    assert clues.visible_name == "Example Cafe"
    assert clues.place_type is PlaceType.CAFE
    assert clues.search_keywords == ["Example Cafe", "coffee"]
    call = sdk.models.calls[0]
    assert call["model"] == "test-model"
    assert call["config"].response_mime_type == "application/json"
    assert call["config"].response_schema is ImageClues
    assert call["contents"][0].inline_data.mime_type == "image/png"
    assert call["contents"][0].inline_data.data == b"fake-image-bytes"


def test_parsed_pydantic_object_is_accepted() -> None:
    expected = ImageClues(visible_name="Example Cafe", place_type=PlaceType.CAFE)
    client, _ = _client(SimpleNamespace(parsed=expected))

    assert _run(client) == expected


def test_json_text_is_parsed_when_parsed_field_is_missing() -> None:
    client, _ = _client(
        SimpleNamespace(
            parsed=None,
            text='{"visible_name":"Example Cafe","place_type":"cafe"}',
        )
    )

    clues = _run(client)

    assert clues.visible_name == "Example Cafe"
    assert clues.place_type is PlaceType.CAFE


def test_missing_optional_fields_become_empty_clues() -> None:
    client, _ = _client(SimpleNamespace(parsed={"visual_clues": ["red door"]}))

    clues = _run(client)

    assert clues.visible_name is None
    assert clues.visible_text == []
    assert clues.place_type is PlaceType.UNKNOWN
    assert clues.visual_clues == ["red door"]


def test_empty_response_maps_to_ai_error() -> None:
    client, _ = _client(SimpleNamespace(parsed=None, text=None))

    with pytest.raises(AppError) as exc_info:
        _run(client)

    assert exc_info.value.code == "ai_error"
    assert exc_info.value.status_code == 502


@pytest.mark.parametrize(
    "parsed",
    [
        {"place_type": "not-a-real-type"},
        {"visible_name": "Example", "visible_text": "not-a-list"},
        {"visible_name": {"nested": "not-a-string"}},
    ],
)
def test_malformed_structured_output_maps_to_ai_error(parsed: dict[str, Any]) -> None:
    client, _ = _client(SimpleNamespace(parsed=parsed))

    with pytest.raises(AppError) as exc_info:
        _run(client)

    assert exc_info.value.code == "ai_error"


def test_sdk_exception_maps_to_ai_error_without_provider_text() -> None:
    client, _ = _client(RuntimeError("secret provider detail"))

    with pytest.raises(AppError) as exc_info:
        _run(client)

    assert exc_info.value.code == "ai_error"
    assert "secret provider detail" not in exc_info.value.message


def test_timeout_maps_to_ai_error() -> None:
    async def slow_response() -> Any:
        await asyncio.sleep(1)
        return SimpleNamespace(parsed={})

    class SlowModels(FakeModels):
        async def generate_content(self, **kwargs: Any) -> Any:
            return await slow_response()

    sdk = FakeSdk(SimpleNamespace(parsed={}))
    sdk.models = SlowModels(SimpleNamespace(parsed={}))
    sdk.aio.models = sdk.models
    client = GeminiClueClient(
        api_key="unused-test-key",
        model="test-model",
        timeout_seconds=0.01,
        sdk_client=sdk,
    )

    with pytest.raises(AppError) as exc_info:
        _run(client)

    assert exc_info.value.code == "ai_error"


def test_aclose_closes_sdk_async_client() -> None:
    client, sdk = _client(SimpleNamespace(parsed={}))

    asyncio.run(client.aclose())

    assert sdk.aio.closed is True


def test_succeeds_on_first_attempt_without_retries() -> None:
    expected = ImageClues(visible_name="First Try Cafe", place_type=PlaceType.CAFE)
    client, sdk = _client(SimpleNamespace(parsed=expected))

    clues = _run(client)

    assert clues == expected
    assert len(sdk.models.calls) == 1


def test_retries_single_503_and_succeeds() -> None:
    expected = ImageClues(visible_name="Balay Dako", place_type=PlaceType.RESTAURANT)
    client, sdk = _client(
        [
            _server_error(503),
            SimpleNamespace(parsed=expected),
        ]
    )

    clues = _run(client)

    assert clues == expected
    assert len(sdk.models.calls) == 2


def test_retries_multiple_transient_503_within_budget_and_succeeds() -> None:
    expected = ImageClues(visible_name="Sky Ranch", place_type=PlaceType.ATTRACTION)
    client, sdk = _client(
        [
            _server_error(503),
            _server_error(503),
            SimpleNamespace(parsed=expected),
        ]
    )

    clues = _run(client)

    assert clues == expected
    assert len(sdk.models.calls) == 3


@pytest.mark.parametrize(
    "transient_exc",
    [
        _server_error(500, status="INTERNAL"),
        _server_error(502, status="BAD_GATEWAY"),
        _server_error(504, status="DEADLINE_EXCEEDED"),
        httpx.ConnectError("transient connect failure"),
        httpx.ReadTimeout("transient read timeout"),
        httpx.RemoteProtocolError("server closed connection"),
    ],
)
def test_retries_other_transient_failures_and_succeeds(
    transient_exc: Exception,
) -> None:
    expected = ImageClues(visible_name="Recovered Spot", place_type=PlaceType.CAFE)
    client, sdk = _client([transient_exc, SimpleNamespace(parsed=expected)])

    clues = _run(client)

    assert clues == expected
    assert len(sdk.models.calls) == 2


def test_503_on_every_attempt_exhausts_retries_and_raises_ai_error() -> None:
    client, sdk = _client(_server_error(503))

    with pytest.raises(AppError) as exc_info:
        _run(client)

    assert len(sdk.models.calls) == MAX_ATTEMPTS
    assert exc_info.value.code == "ai_error"
    assert exc_info.value.status_code == 502
    assert exc_info.value.message == AI_ERROR_MESSAGE
    assert exc_info.value.details is None


@pytest.mark.parametrize(
    "non_retryable_exc",
    [
        _client_error(400, message="Invalid image bytes", status="INVALID_ARGUMENT"),
        _client_error(401, message="Invalid API key", status="UNAUTHENTICATED"),
        _client_error(403, message="Permission denied", status="PERMISSION_DENIED"),
        _client_error(404, message="Model not found", status="NOT_FOUND"),
        _client_error(429, message="Quota exceeded", status="RESOURCE_EXHAUSTED"),
        _server_error(501, message="Not implemented", status="UNIMPLEMENTED"),
        httpx.LocalProtocolError("malformed client header"),
        httpx.ProxyError("proxy configuration error"),
        RuntimeError("unexpected local sdk failure"),
    ],
)
def test_non_retryable_errors_are_not_retried(non_retryable_exc: Exception) -> None:
    client, sdk = _client(non_retryable_exc)

    with pytest.raises(AppError) as exc_info:
        _run(client)

    assert len(sdk.models.calls) == 1
    assert exc_info.value.code == "ai_error"
    assert exc_info.value.status_code == 502
    assert exc_info.value.message == AI_ERROR_MESSAGE


def test_timeout_during_retry_attempt_maps_to_ai_error() -> None:
    async def outcome(attempt_num: int) -> Any:
        if attempt_num == 1:
            return _server_error(503)
        await asyncio.sleep(0.5)
        return SimpleNamespace(parsed={})

    client, sdk = _client(
        outcome,
        timeout_seconds=0.05,
        max_attempts=3,
        base_retry_delay_seconds=0.005,
        max_retry_delay_seconds=0.01,
    )

    with pytest.raises(AppError) as exc_info:
        _run(client)

    assert len(sdk.models.calls) == 2
    assert exc_info.value.code == "ai_error"
    assert exc_info.value.status_code == 502
    assert exc_info.value.message == AI_ERROR_MESSAGE


def test_skips_retry_when_delay_exceeds_remaining_deadline(
    caplog: pytest.LogCaptureFixture,
) -> None:
    client, sdk = _client(
        _server_error(503),
        timeout_seconds=0.2,
        max_attempts=3,
        base_retry_delay_seconds=5.0,
        max_retry_delay_seconds=5.0,
    )

    started = time.monotonic()
    with caplog.at_level(logging.WARNING, logger="api.integrations.gemini"):
        with pytest.raises(AppError) as exc_info:
            _run(client)
    elapsed = time.monotonic() - started

    assert len(sdk.models.calls) == 1
    assert exc_info.value.code == "ai_error"
    assert exc_info.value.status_code == 502
    assert "deadline budget" in caplog.text
    assert "timed out" not in caplog.text
    assert elapsed < 0.1


@pytest.mark.parametrize("configured_max", [1, 2, 3, 4])
def test_retry_count_never_exceeds_configured_maximum(configured_max: int) -> None:
    client, sdk = _client(
        _server_error(503),
        max_attempts=configured_max,
    )

    with pytest.raises(AppError) as exc_info:
        _run(client)

    assert len(sdk.models.calls) == configured_max
    assert exc_info.value.code == "ai_error"


def test_original_error_and_sensitive_data_stay_hidden_from_error_and_logs(
    caplog: pytest.LogCaptureFixture,
) -> None:
    secret_body = "SENSITIVE_PROVIDER_BODY_TOKEN_XYZ"
    client, sdk = _client(
        _server_error(503, message=secret_body),
        max_attempts=2,
    )

    with caplog.at_level(logging.WARNING, logger="api.integrations.gemini"):
        with pytest.raises(AppError) as exc_info:
            asyncio.run(
                client.extract_clues(
                    image_bytes=b"SECRET_IMAGE_BYTES_123",
                    mime_type="image/png",
                )
            )

    assert len(sdk.models.calls) == 2
    assert exc_info.value.message == AI_ERROR_MESSAGE
    assert secret_body not in exc_info.value.message
    assert "unused-test-key" not in exc_info.value.message
    assert "SECRET_IMAGE_BYTES_123" not in exc_info.value.message

    log_text = caplog.text
    assert log_text
    assert "category=server_error" in log_text
    assert "status=503" in log_text
    assert secret_body not in log_text
    assert "unused-test-key" not in log_text
    assert "SECRET_IMAGE_BYTES_123" not in log_text
    assert "Inspect this image" not in log_text


def test_client_error_secret_is_hidden_from_error_and_logs(
    caplog: pytest.LogCaptureFixture,
) -> None:
    secret_key_detail = "API key AIzaSySECRET_DO_NOT_LOG is invalid"
    client, sdk = _client(
        _client_error(403, message=secret_key_detail, status="PERMISSION_DENIED"),
    )

    with caplog.at_level(logging.WARNING, logger="api.integrations.gemini"):
        with pytest.raises(AppError) as exc_info:
            _run(client)

    assert len(sdk.models.calls) == 1
    assert exc_info.value.message == AI_ERROR_MESSAGE
    assert secret_key_detail not in exc_info.value.message
    assert "category=client_error" in caplog.text
    assert "status=403" in caplog.text
    assert secret_key_detail not in caplog.text


def test_exponential_backoff_with_jitter_is_bounded(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr("api.integrations.gemini.random.uniform", lambda a, b: b)

    delay_0 = _compute_retry_delay(
        0, base_delay_seconds=1.0, max_delay_seconds=4.0
    )
    delay_1 = _compute_retry_delay(
        1, base_delay_seconds=1.0, max_delay_seconds=4.0
    )
    delay_2 = _compute_retry_delay(
        2, base_delay_seconds=1.0, max_delay_seconds=4.0
    )

    assert delay_0 == pytest.approx(1.25)
    assert delay_1 == pytest.approx(2.5)
    assert delay_2 == pytest.approx(4.0)


def test_extract_clues_applies_increasing_backoff_delays_between_retries(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    recorded_sleeps: list[float] = []
    real_sleep = asyncio.sleep

    async def fake_sleep(delay: float) -> None:
        recorded_sleeps.append(delay)
        await real_sleep(0)

    monkeypatch.setattr("api.integrations.gemini.random.uniform", lambda a, b: b)
    monkeypatch.setattr("api.integrations.gemini.asyncio.sleep", fake_sleep)

    client, sdk = _client(
        _server_error(503),
        timeout_seconds=30.0,
        max_attempts=3,
        base_retry_delay_seconds=1.0,
        max_retry_delay_seconds=4.0,
    )

    with pytest.raises(AppError):
        _run(client)

    assert len(sdk.models.calls) == 3
    assert recorded_sleeps == [pytest.approx(1.25), pytest.approx(2.5)]


def test_cancellation_propagates_without_retrying_or_mapping_to_ai_error() -> None:
    async def run_and_cancel() -> None:
        started = asyncio.Event()

        async def slow_outcome(attempt_num: int) -> Any:
            started.set()
            await asyncio.sleep(10)
            return SimpleNamespace(parsed={})

        client, sdk = _client(slow_outcome, timeout_seconds=5.0)
        task = asyncio.create_task(
            client.extract_clues(image_bytes=b"img", mime_type="image/png")
        )
        await started.wait()
        task.cancel()
        with pytest.raises(asyncio.CancelledError):
            await task
        assert len(sdk.models.calls) == 1

    asyncio.run(run_and_cancel())


def test_cancellation_during_retry_sleep_propagates_without_retrying() -> None:
    async def run_and_cancel_during_sleep() -> None:
        client, sdk = _client(
            _server_error(503),
            timeout_seconds=5.0,
            max_attempts=3,
            base_retry_delay_seconds=1.0,
            max_retry_delay_seconds=4.0,
        )
        task = asyncio.create_task(
            client.extract_clues(image_bytes=b"img", mime_type="image/png")
        )
        # Allow attempt 1 to fail and enter the 1s backoff sleep.
        await asyncio.sleep(0.02)
        task.cancel()
        with pytest.raises(asyncio.CancelledError):
            await task
        assert len(sdk.models.calls) == 1

    asyncio.run(run_and_cancel_during_sleep())
