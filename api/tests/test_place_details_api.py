"""API tests for ``GET /api/v1/places/{provider_place_id}``.

The provider dependency is overridden with a fake, so these tests run in-process without a network
call or credential.
"""

from collections.abc import Iterator
from typing import Any

import pytest
from fastapi.testclient import TestClient

from api.core.errors import AppError
from api.integrations.geoapify import ProviderPlaceDetail, ProviderPlaceImage
from api.main import app
from api.routers.places import get_places_client

OLIVAREZ_PLAZA = {"latitude": 14.1175347, "longitude": 120.9619564}
ALFONSO_CAVITE = {"latitude": 14.1380464, "longitude": 120.8554205}

INSIDE = ProviderPlaceDetail(
    provider_place_id="test-place-olivarez",
    name="Olivarez Plaza",
    categories=("commercial.shopping_mall", "commercial"),
    address="Tagaytay - Nasugbu Hwy, Tagaytay",
    latitude=14.1175347,
    longitude=120.9619564,
    website="https://example.com/olivarez-plaza",
    opening_hours="Mo-Su 10:00-21:00",
    description="A synthetic fixture place.",
    image=ProviderPlaceImage(
        url="https://upload.wikimedia.org/wikipedia/commons/example.jpg",
        source_reference="Category:Olivarez Plaza",
        attribution="© OpenStreetMap contributors",
        source_url="https://www.openstreetmap.org/copyright",
        license="Open Database License",
    ),
)
OUTSIDE = ProviderPlaceDetail(
    provider_place_id="test-place-alfonso",
    name="Outside Tagaytay",
    categories=("catering.restaurant",),
    address="Alfonso, Cavite",
    latitude=14.1380464,
    longitude=120.8554205,
    website=None,
    opening_hours=None,
    description=None,
)


class FakePlaceDetailsClient:
    def __init__(
        self,
        detail: ProviderPlaceDetail | None = None,
        *,
        error: AppError | None = None,
    ) -> None:
        self.detail = detail
        self.error = error
        self.calls: list[str] = []

    async def get_place_details(
        self, *, provider_place_id: str
    ) -> ProviderPlaceDetail | None:
        self.calls.append(provider_place_id)
        if self.error is not None:
            raise self.error
        return self.detail


@pytest.fixture
def fake_client() -> FakePlaceDetailsClient:
    return FakePlaceDetailsClient()


@pytest.fixture
def api(fake_client: FakePlaceDetailsClient) -> Iterator[TestClient]:
    app.dependency_overrides[get_places_client] = lambda: fake_client
    try:
        with TestClient(app) as test_client:
            yield test_client
    finally:
        app.dependency_overrides.clear()


def test_details_returns_a_normalized_place_with_attribution(
    api: TestClient, fake_client: FakePlaceDetailsClient
) -> None:
    fake_client.detail = INSIDE

    response = api.get("/api/v1/places/test-place-olivarez")

    assert response.status_code == 200
    body = response.json()
    assert body["area"] == "Tagaytay City"
    assert body["attribution"] == [
        "© OpenStreetMap contributors",
        "Powered by Geoapify",
    ]
    place = body["place"]
    assert place["provider_place_id"] == "test-place-olivarez"
    assert place["name"] == "Olivarez Plaza"
    assert place["app_category"] == "shopping"
    assert place["website"] == "https://example.com/olivarez-plaza"
    assert place["opening_hours"] == "Mo-Su 10:00-21:00"
    assert place["description"] == "A synthetic fixture place."
    assert place["image"] == {
        "url": "https://upload.wikimedia.org/wikipedia/commons/example.jpg",
        "attribution": (
            "Wikimedia Commons: Category:Olivarez Plaza · © OpenStreetMap "
            "contributors · License: Open Database License"
        ),
        "source_url": "https://www.openstreetmap.org/copyright",
    }
    # Raw provider fields must not be part of the public contract.
    assert "categories" not in place
    assert "datasource" not in place
    assert "wiki_and_media" not in place


def test_details_without_an_image_remains_valid(
    api: TestClient, fake_client: FakePlaceDetailsClient
) -> None:
    fake_client.detail = ProviderPlaceDetail(
        provider_place_id="test-place-olivarez",
        name="Olivarez Plaza",
        categories=("commercial.shopping_mall",),
        address="Tagaytay - Nasugbu Hwy, Tagaytay",
        latitude=14.1175347,
        longitude=120.9619564,
        website=None,
        opening_hours=None,
        description=None,
    )

    response = api.get("/api/v1/places/test-place-olivarez")

    assert response.status_code == 200
    assert response.json()["place"]["image"] is None


def test_details_rejects_a_malformed_identifier_without_calling_the_provider(
    api: TestClient, fake_client: FakePlaceDetailsClient
) -> None:
    response = api.get("/api/v1/places/bad$id")

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "invalid_request"
    assert fake_client.calls == []


def test_details_rejects_a_too_short_identifier_without_calling_the_provider(
    api: TestClient, fake_client: FakePlaceDetailsClient
) -> None:
    response = api.get("/api/v1/places/ab")

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "invalid_request"
    assert fake_client.calls == []


def test_details_returns_no_results_for_an_unavailable_place(
    api: TestClient, fake_client: FakePlaceDetailsClient
) -> None:
    fake_client.detail = None

    response = api.get("/api/v1/places/test-place-missing")

    assert response.status_code == 404
    body = response.json()
    assert body["error"]["code"] == "no_results"
    assert "provider" not in body["error"]["message"].lower()


def test_details_rejects_a_place_outside_tagaytay(
    api: TestClient, fake_client: FakePlaceDetailsClient
) -> None:
    fake_client.detail = OUTSIDE

    response = api.get("/api/v1/places/test-place-alfonso")

    assert response.status_code == 422
    body = response.json()
    assert body["error"]["code"] == "out_of_scope"
    assert body["error"]["details"]["supported_area"] == "Tagaytay City"


def test_details_maps_provider_quota_without_leaking_provider_text(
    api: TestClient, fake_client: FakePlaceDetailsClient
) -> None:
    fake_client.error = AppError(
        code="quota_exceeded",
        message="The place service has reached its usage limit.",
        status_code=429,
    )

    response = api.get("/api/v1/places/test-place-olivarez")

    assert response.status_code == 429
    assert response.json()["error"]["code"] == "quota_exceeded"
    assert "Geoapify" not in response.text


def test_details_maps_provider_timeout(
    api: TestClient, fake_client: FakePlaceDetailsClient
) -> None:
    fake_client.error = AppError(
        code="provider_timeout",
        message="Place details took too long. Please try again.",
        status_code=504,
    )

    response = api.get("/api/v1/places/test-place-olivarez")

    assert response.status_code == 504
    assert response.json()["error"]["code"] == "provider_timeout"


def test_details_maps_other_provider_errors(
    api: TestClient, fake_client: FakePlaceDetailsClient
) -> None:
    fake_client.error = AppError(
        code="provider_error",
        message="Place details are temporarily unavailable. Please try again.",
        status_code=502,
    )

    response = api.get("/api/v1/places/test-place-olivarez")

    assert response.status_code == 502
    assert response.json()["error"]["code"] == "provider_error"


def test_search_route_is_not_shadowed_by_the_details_route(
    api: TestClient, fake_client: FakePlaceDetailsClient
) -> None:
    response = api.get("/api/v1/places/search")

    # The search endpoint's own validation runs; the details route is not matched.
    assert response.status_code == 422
    assert response.json()["error"]["details"][0]["type"] == "missing_search_term"
    assert fake_client.calls == []
