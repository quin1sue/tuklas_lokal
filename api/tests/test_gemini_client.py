"""Offline tests for the Gemini clue client using a fake SDK surface."""

import asyncio
from types import SimpleNamespace
from typing import Any

import pytest

from api.core.errors import AppError
from api.integrations.gemini import GeminiClueClient
from api.schemas.identify import ImageClues, PlaceType


class FakeModels:
    def __init__(self, response: Any) -> None:
        self.response = response
        self.calls: list[dict[str, Any]] = []

    async def generate_content(self, **kwargs: Any) -> Any:
        self.calls.append(kwargs)
        if isinstance(self.response, Exception):
            raise self.response
        return self.response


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
    response: Any, *, timeout_seconds: float = 1.0
) -> tuple[GeminiClueClient, FakeSdk]:
    sdk = FakeSdk(response)
    client = GeminiClueClient(
        api_key="unused-test-key",
        model="test-model",
        timeout_seconds=timeout_seconds,
        sdk_client=sdk,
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
