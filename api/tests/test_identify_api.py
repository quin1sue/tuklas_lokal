"""API tests for ``POST /api/v1/identify`` using fake AI and place clients."""

from collections.abc import Iterator
from io import BytesIO
from typing import Any

import pytest
from fastapi.testclient import TestClient
from PIL import Image

from api.core.errors import AppError
from api.integrations.geoapify import ProviderPlace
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
