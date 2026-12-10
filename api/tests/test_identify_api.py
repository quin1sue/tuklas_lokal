"""API tests for ``POST /api/v1/identify`` using fake AI and place clients."""

import asyncio
from collections.abc import Iterator
from io import BytesIO
from types import SimpleNamespace
from typing import Any

import pytest
from fastapi.testclient import TestClient
from google.genai.errors import ServerError
from PIL import Image
from starlette.requests import Request

from api.core.config import Settings, get_settings
from api.core.errors import AppError
from api.integrations.gemini import AI_ERROR_MESSAGE, MAX_ATTEMPTS, GeminiClueClient
from api.integrations.geoapify import PROVIDER_TIMEOUT_MESSAGE, ProviderPlace
from api.main import app
from api.routers.identify import get_clue_client
from api.routers.places import get_places_client
from api.schemas.identify import ImageClues, PlaceType

INSIDE = ProviderPlace(
    provider_place_id="place-balay",
    name="Balay Dako",
    categories=("catering.restaurant",),
    address="Tagaytay - Nasugbu Hwy, Tagaytay",
    latitude=14.1175347,
    longitude=120.9619564,
    distance_meters=None,
)
OUTSIDE = ProviderPlace(
    provider_place_id="place-alfonso",
    name="Balay Dako Outside",
    categories=("catering.restaurant",),
    address="Alfonso, Cavite",
    latitude=14.1380464,
    longitude=120.8554205,
    distance_meters=None,
)


def _png_bytes() -> bytes:
    buffer = BytesIO()
    Image.new("RGB", (8, 8), "white").save(buffer, format="PNG")
    return buffer.getvalue()


class FakeClueClient:
    def __init__(
        self,
        clues: ImageClues | None = None,
        *,
        error: AppError | None = None,
    ) -> None:
        self.clues = clues or ImageClues(
            visible_name="Balay Dako",
            visible_text=["Tagaytay"],
            place_type=PlaceType.RESTAURANT,
            search_keywords=["Balay Dako"],
        )
        self.error = error
        self.calls: list[dict[str, Any]] = []

    async def extract_clues(
        self, *, image_bytes: bytes, mime_type: str
    ) -> ImageClues:
        self.calls.append(
            {"image_size": len(image_bytes), "mime_type": mime_type}
        )
        if self.error is not None:
            raise self.error
        return self.clues


class FakePlacesClient:
    def __init__(
        self,
        places: tuple[ProviderPlace, ...] = (),
        *,
        error: AppError | None = None,
    ) -> None:
        self.places = places
        self.error = error
        self.calls: list[dict[str, Any]] = []

    async def search_places(self, **kwargs: Any) -> tuple[ProviderPlace, ...]:
        self.calls.append(kwargs)
        if self.error is not None:
            raise self.error
        return self.places


@pytest.fixture
def clue_client() -> FakeClueClient:
    return FakeClueClient()


@pytest.fixture
def places_client() -> FakePlacesClient:
    return FakePlacesClient((INSIDE,))


@pytest.fixture
def api(
    clue_client: FakeClueClient, places_client: FakePlacesClient
) -> Iterator[TestClient]:
    app.dependency_overrides[get_clue_client] = lambda: clue_client
    app.dependency_overrides[get_places_client] = lambda: places_client
    try:
        with TestClient(app) as test_client:
            yield test_client
    finally:
        app.dependency_overrides.clear()


def test_identify_returns_provider_backed_match_without_confidence(
    api: TestClient, clue_client: FakeClueClient
) -> None:
    response = api.post(
        "/api/v1/identify",
        files={"image": ("place.png", _png_bytes(), "image/png")},
    )

    assert response.status_code == 200
    body = response.json()
    assert body["outcome"] == "matched"
    assert body["area"] == "Tagaytay City"
    assert body["attribution"] == [
        "© OpenStreetMap contributors",
        "Powered by Geoapify",
    ]
    assert len(body["matches"]) == 1
    match = body["matches"][0]
    assert match["place"]["provider_place_id"] == "place-balay"
    assert match["place"]["name"] == "Balay Dako"
    assert match["match_reasons"]
    assert "score" not in match
    assert "confidence" not in response.text
    assert clue_client.calls[0]["mime_type"] == "image/png"
    assert clue_client.calls[0]["image_size"] > 0


def test_identify_rejects_a_corrupt_image_before_calling_ai(
    api: TestClient, clue_client: FakeClueClient
) -> None:
    response = api.post(
        "/api/v1/identify",
        files={"image": ("place.png", b"not an image", "image/png")},
    )

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "invalid_image"
    assert clue_client.calls == []


def test_identify_rejects_an_unsupported_image_type(
    api: TestClient, clue_client: FakeClueClient
) -> None:
    response = api.post(
        "/api/v1/identify",
        files={"image": ("place.gif", b"GIF89a", "image/gif")},
    )

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "invalid_image"
    assert clue_client.calls == []


def test_identify_requires_an_image(api: TestClient) -> None:
    response = api.post("/api/v1/identify")

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "invalid_request"


def test_ai_failure_returns_ai_error_not_no_matches(
    api: TestClient, clue_client: FakeClueClient
) -> None:
    clue_client.error = AppError(
        code="ai_error",
        message="Photo identification is temporarily unavailable.",
        status_code=502,
    )

    response = api.post(
        "/api/v1/identify",
        files={"image": ("place.png", _png_bytes(), "image/png")},
    )

    assert response.status_code == 502
    assert response.json()["error"]["code"] == "ai_error"
    assert "no_matches" not in response.text


def test_provider_failure_returns_provider_error(
    api: TestClient, places_client: FakePlacesClient
) -> None:
    places_client.error = AppError(
        code="provider_error",
        message="Place search is temporarily unavailable.",
        status_code=502,
    )

    response = api.post(
        "/api/v1/identify",
        files={"image": ("place.png", _png_bytes(), "image/png")},
    )

    assert response.status_code == 502
    assert response.json()["error"]["code"] == "provider_error"


def test_out_of_boundary_candidates_are_filtered_to_no_matches(
    api: TestClient, places_client: FakePlacesClient
) -> None:
    places_client.places = (OUTSIDE,)

    response = api.post(
        "/api/v1/identify",
        files={"image": ("place.png", _png_bytes(), "image/png")},
    )

    assert response.status_code == 200
    assert response.json()["outcome"] == "no_matches"
    assert response.json()["matches"] == []


def test_insufficient_evidence_skips_places_and_returns_empty_matches(
    api: TestClient,
    clue_client: FakeClueClient,
    places_client: FakePlacesClient,
) -> None:
    clue_client.clues = ImageClues(
        visual_clues=["a plain wall"], place_type=PlaceType.UNKNOWN
    )

    response = api.post(
        "/api/v1/identify",
        files={"image": ("place.png", _png_bytes(), "image/png")},
    )

    assert response.status_code == 200
    assert response.json()["outcome"] == "insufficient_evidence"
    assert response.json()["matches"] == []
    assert places_client.calls == []


def _gemini_sdk(outcomes: list[Any]) -> Any:
    class Models:
        def __init__(self) -> None:
            self.calls = 0

        async def generate_content(self, **_kwargs: Any) -> Any:
            item = outcomes[min(self.calls, len(outcomes) - 1)]
            self.calls += 1
            if isinstance(item, BaseException):
                raise item
            return item

    models = Models()
    return SimpleNamespace(models=models, aio=SimpleNamespace(models=models))


def test_identify_recovers_from_transient_503_via_gemini_client(
    places_client: FakePlacesClient,
) -> None:
    sdk = _gemini_sdk(
        [
            ServerError(
                503,
                {"error": {"code": 503, "message": "high demand", "status": "UNAVAILABLE"}},
            ),
            SimpleNamespace(
                parsed=ImageClues(
                    visible_name="Balay Dako",
                    visible_text=["Tagaytay"],
                    place_type=PlaceType.RESTAURANT,
                    search_keywords=["Balay Dako"],
                )
            ),
        ]
    )
    real_client = GeminiClueClient(
        api_key="test-key",
        model="test-model",
        timeout_seconds=1.0,
        sdk_client=sdk,
        base_retry_delay_seconds=0.001,
        max_retry_delay_seconds=0.01,
    )
    app.dependency_overrides[get_clue_client] = lambda: real_client
    app.dependency_overrides[get_places_client] = lambda: places_client
    try:
        with TestClient(app) as client:
            response = client.post(
                "/api/v1/identify",
                files={"image": ("place.png", _png_bytes(), "image/png")},
            )
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 200
    assert response.json()["outcome"] == "matched"
    assert sdk.models.calls == 2
    assert len(places_client.calls) >= 1


def test_identify_returns_ai_error_and_skips_geoapify_when_503_exhausted(
    places_client: FakePlacesClient,
) -> None:
    secret_provider_msg = "INTERNAL_PROVIDER_STACK_OR_DETAIL"
    sdk = _gemini_sdk(
        [
            ServerError(
                503,
                {
                    "error": {
                        "code": 503,
                        "message": secret_provider_msg,
                        "status": "UNAVAILABLE",
                    }
                },
            )
        ]
    )
    real_client = GeminiClueClient(
        api_key="test-key",
        model="test-model",
        timeout_seconds=1.0,
        sdk_client=sdk,
        base_retry_delay_seconds=0.001,
        max_retry_delay_seconds=0.01,
    )
    app.dependency_overrides[get_clue_client] = lambda: real_client
    app.dependency_overrides[get_places_client] = lambda: places_client
    try:
        with TestClient(app) as client:
            response = client.post(
                "/api/v1/identify",
                files={"image": ("place.png", _png_bytes(), "image/png")},
            )
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 502
    assert response.json() == {
        "error": {
            "code": "ai_error",
            "message": AI_ERROR_MESSAGE,
        }
    }
    assert secret_provider_msg not in response.text
    assert sdk.models.calls == MAX_ATTEMPTS
    assert places_client.calls == []


def test_identify_enforces_overall_deadline_when_geoapify_is_slow(
    clue_client: FakeClueClient,
) -> None:
    class SlowPlacesClient(FakePlacesClient):
        async def search_places(self, **kwargs: Any) -> tuple[ProviderPlace, ...]:
            self.calls.append(kwargs)
            await asyncio.sleep(0.5)
            return (INSIDE,)

    slow_places = SlowPlacesClient()
    app.dependency_overrides[get_clue_client] = lambda: clue_client
    app.dependency_overrides[get_places_client] = lambda: slow_places
    app.dependency_overrides[get_settings] = lambda: Settings(
        identify_timeout_seconds=0.05
    )
    try:
        with TestClient(app) as client:
            response = client.post(
                "/api/v1/identify",
                files={"image": ("place.png", _png_bytes(), "image/png")},
            )
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 504
    assert response.json() == {
        "error": {
            "code": "provider_timeout",
            "message": PROVIDER_TIMEOUT_MESSAGE,
        }
    }


def test_identify_enforces_collective_deadline_across_ai_and_geoapify() -> None:
    class SlowClueClient(FakeClueClient):
        async def extract_clues(
            self, *, image_bytes: bytes, mime_type: str
        ) -> ImageClues:
            self.calls.append(
                {"image_size": len(image_bytes), "mime_type": mime_type}
            )
            await asyncio.sleep(0.04)
            return self.clues

    class SlowPlacesClient(FakePlacesClient):
        async def search_places(self, **kwargs: Any) -> tuple[ProviderPlace, ...]:
            self.calls.append(kwargs)
            await asyncio.sleep(0.04)
            return (INSIDE,)

    slow_clue = SlowClueClient()
    slow_places = SlowPlacesClient()
    app.dependency_overrides[get_clue_client] = lambda: slow_clue
    app.dependency_overrides[get_places_client] = lambda: slow_places
    app.dependency_overrides[get_settings] = lambda: Settings(
        ai_timeout_seconds=1.0,
        identify_timeout_seconds=0.06,
    )
    try:
        with TestClient(app) as client:
            response = client.post(
                "/api/v1/identify",
                files={"image": ("place.png", _png_bytes(), "image/png")},
            )
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 504
    assert response.json() == {
        "error": {
            "code": "provider_timeout",
            "message": PROVIDER_TIMEOUT_MESSAGE,
        }
    }
    assert len(slow_clue.calls) == 1
    assert len(slow_places.calls) == 1


def test_identify_skips_geoapify_when_client_disconnects_during_ai(
    places_client: FakePlacesClient,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    class DisconnectingClueClient(FakeClueClient):
        pass

    disconnect_calls = 0

    async def fake_is_disconnected(self: Request) -> bool:
        nonlocal disconnect_calls
        disconnect_calls += 1
        # First check (before Gemini) is connected; second check (after Gemini) is disconnected.
        return disconnect_calls >= 2

    monkeypatch.setattr(Request, "is_disconnected", fake_is_disconnected)
    clue = DisconnectingClueClient()
    app.dependency_overrides[get_clue_client] = lambda: clue
    app.dependency_overrides[get_places_client] = lambda: places_client
    try:
        with TestClient(app) as client:
            response = client.post(
                "/api/v1/identify",
                files={"image": ("place.png", _png_bytes(), "image/png")},
            )
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 499
    assert len(clue.calls) == 1
    assert places_client.calls == []


def test_identify_aborts_before_gemini_when_client_already_disconnected(
    clue_client: FakeClueClient,
    places_client: FakePlacesClient,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    async def always_disconnected(self: Request) -> bool:
        return True

    monkeypatch.setattr(Request, "is_disconnected", always_disconnected)
    app.dependency_overrides[get_clue_client] = lambda: clue_client
    app.dependency_overrides[get_places_client] = lambda: places_client
    try:
        with TestClient(app) as client:
            response = client.post(
                "/api/v1/identify",
                files={"image": ("place.png", _png_bytes(), "image/png")},
            )
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 499
    assert clue_client.calls == []
    assert places_client.calls == []
