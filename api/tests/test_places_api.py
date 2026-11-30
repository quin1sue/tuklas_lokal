"""API tests for ``GET /api/v1/places/search``.

The provider dependency is overridden with a fake, so these tests run in-process without a network
call or credential.
"""

from collections.abc import Iterator
from typing import Any

import pytest
from fastapi.testclient import TestClient

from api.core.errors import AppError
from api.integrations.geoapify import ProviderPlace
from api.main import app
from api.routers.places import get_places_client
from api.schemas.place import AppCategory
from api.services.categories import CATEGORY_PROVIDER_KEYS

OLIVAREZ_PLAZA = {"latitude": 14.1175347, "longitude": 120.9619564}
ALFONSO_CAVITE = {"latitude": 14.1380464, "longitude": 120.8554205}
INSIDE = ProviderPlace(
    provider_place_id="test-place-olivarez",
    name="Olivarez Plaza",
    categories=("commercial.shopping_mall", "commercial"),
    address="Tagaytay - Nasugbu Hwy, Tagaytay",
    latitude=14.1175347,
    longitude=120.9619564,
    distance_meters=42.5,
)
OUTSIDE = ProviderPlace(
    provider_place_id="test-place-alfonso",
    name="Outside Tagaytay",
    categories=("catering.restaurant",),
    address="Alfonso, Cavite",
    latitude=14.1380464,
    longitude=120.8554205,
    distance_meters=None,
)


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
def api(fake_client: FakePlacesClient) -> Iterator[TestClient]:
    app.dependency_overrides[get_places_client] = lambda: fake_client
    try:
        with TestClient(app) as test_client:
            yield test_client
    finally:
        app.dependency_overrides.clear()


@pytest.fixture
def fake_client() -> FakePlacesClient:
    return FakePlacesClient()


def test_search_returns_normalized_in_scope_places_with_attribution(
    api: TestClient, fake_client: FakePlacesClient
) -> None:
    fake_client.places = (INSIDE, OUTSIDE)

    response = api.get(
        "/api/v1/places/search",
        params={"name": "Plaza", "category": "shopping", **OLIVAREZ_PLAZA},
    )

    assert response.status_code == 200
    body = response.json()
    assert body["count"] == 1
    assert body["area"] == "Tagaytay City"
    assert body["attribution"] == [
        "© OpenStreetMap contributors",
        "Powered by Geoapify",
    ]
    place = body["places"][0]
    assert place["provider_place_id"] == "test-place-olivarez"
    assert place["app_category"] == "shopping"
    assert place["distance_meters"] == 42.5
    # Raw provider keys must not be part of the public contract.
    assert "categories" not in place


def test_search_with_no_results_is_a_200_empty_state(api: TestClient) -> None:
    response = api.get("/api/v1/places/search", params={"name": "Nowhere"})

    assert response.status_code == 200
    assert response.json()["places"] == []
    assert response.json()["count"] == 0


def test_search_requires_a_name_or_category(
    api: TestClient, fake_client: FakePlacesClient
) -> None:
    response = api.get("/api/v1/places/search")

    assert response.status_code == 422
    body = response.json()
    assert body["error"]["code"] == "invalid_request"
    assert body["error"]["details"][0]["field"] == "query"
    assert fake_client.calls == []


def test_search_rejects_half_an_origin(
    api: TestClient, fake_client: FakePlacesClient
) -> None:
    response = api.get(
        "/api/v1/places/search",
        params={"name": "Plaza", "latitude": OLIVAREZ_PLAZA["latitude"]},
    )

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "invalid_request"
    assert response.json()["error"]["details"][0]["type"] == "missing_pair"
    assert fake_client.calls == []


def test_search_rejects_an_out_of_scope_origin(
    api: TestClient, fake_client: FakePlacesClient
) -> None:
    response = api.get(
        "/api/v1/places/search",
        params={"name": "Plaza", **ALFONSO_CAVITE},
    )

    assert response.status_code == 422
    body = response.json()
    assert body["error"]["code"] == "out_of_scope"
    assert body["error"]["details"]["supported_area"] == "Tagaytay City"
    assert fake_client.calls == []


def test_search_rejects_an_unknown_category(api: TestClient) -> None:
    response = api.get(
        "/api/v1/places/search", params={"category": "not-a-category"}
    )

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "invalid_request"


def test_search_rejects_a_limit_above_the_cap(api: TestClient) -> None:
    response = api.get(
        "/api/v1/places/search", params={"name": "Plaza", "limit": 51}
    )

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "invalid_request"


def test_provider_quota_error_uses_the_envelope_without_provider_text(
    fake_client: FakePlacesClient,
) -> None:
    fake_client.error = AppError(
        code="quota_exceeded",
        message="The place search service has reached its usage limit.",
        status_code=429,
    )
    app.dependency_overrides[get_places_client] = lambda: fake_client
    try:
        with TestClient(app) as test_client:
            response = test_client.get(
                "/api/v1/places/search", params={"name": "Plaza"}
            )
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 429
    assert response.json()["error"]["code"] == "quota_exceeded"
    assert "Geoapify" not in response.text


@pytest.mark.parametrize("category", list(AppCategory))
def test_each_supported_category_is_accepted_for_category_only_search(
    api: TestClient,
    fake_client: FakePlacesClient,
    category: AppCategory,
) -> None:
    fake_client.places = (INSIDE,)

    response = api.get(
        "/api/v1/places/search", params={"category": category.value}
    )

    assert response.status_code == 200
    body = response.json()
    assert body["count"] == 1
    assert body["places"][0]["app_category"] == category.value
    assert fake_client.calls[0]["categories"] == CATEGORY_PROVIDER_KEYS[category]
    assert fake_client.calls[0]["name"] is None


def test_name_only_search_is_still_supported(
    api: TestClient, fake_client: FakePlacesClient
) -> None:
    fake_client.places = (INSIDE,)

    response = api.get("/api/v1/places/search", params={"name": "Plaza"})

    assert response.status_code == 200
    assert response.json()["places"][0]["app_category"] == "shopping"
    assert fake_client.calls[0]["name"] == "Plaza"


def test_provider_timeout_uses_the_envelope(fake_client: FakePlacesClient) -> None:
    fake_client.error = AppError(
        code="provider_timeout",
        message="Place search took too long. Please try again.",
        status_code=504,
    )
    app.dependency_overrides[get_places_client] = lambda: fake_client
    try:
        with TestClient(app) as test_client:
            response = test_client.get(
                "/api/v1/places/search", params={"name": "Plaza"}
            )
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 504
    assert response.json()["error"]["code"] == "provider_timeout"
