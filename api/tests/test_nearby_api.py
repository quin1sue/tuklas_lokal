"""API tests for ``GET /api/v1/discover/nearby``.

The provider dependency is overridden with a fake, so these tests make no network request and need
no real credential.
"""

from collections.abc import Iterator
from math import degrees
from typing import Any

import pytest
from fastapi.testclient import TestClient

from api.core.errors import AppError
from api.integrations.geoapify import ProviderPlace
from api.main import app
from api.routers.places import get_places_client
from api.schemas.place import AppCategory
from api.services.categories import CATEGORY_PROVIDER_KEYS, provider_keys
from api.utils.geo import EARTH_RADIUS_METERS

OLIVAREZ_PLAZA = {"latitude": 14.1175347, "longitude": 120.9619564}
ALFONSO_CAVITE = {"latitude": 14.1380464, "longitude": 120.8554205}


def _north(latitude: float, distance_m: float) -> float:
    return latitude + degrees(distance_m / EARTH_RADIUS_METERS)


def _place(
    *,
    place_id: str = "nearby-place",
    distance_m: float = 500,
    categories: tuple[str, ...] = ("catering.cafe",),
) -> ProviderPlace:
    return ProviderPlace(
        provider_place_id=place_id,
        name="Nearby Place",
        categories=categories,
        address="Tagaytay, Cavite",
        latitude=_north(OLIVAREZ_PLAZA["latitude"], distance_m),
        longitude=OLIVAREZ_PLAZA["longitude"],
        distance_meters=9_999.0,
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
def fake_client() -> FakePlacesClient:
    return FakePlacesClient()


@pytest.fixture
def api(fake_client: FakePlacesClient) -> Iterator[TestClient]:
    app.dependency_overrides[get_places_client] = lambda: fake_client
    try:
        with TestClient(app) as test_client:
            yield test_client
    finally:
        app.dependency_overrides.clear()


def test_nearby_returns_normalized_places_with_distance_and_attribution(
    api: TestClient, fake_client: FakePlacesClient
) -> None:
    fake_client.places = (_place(),)

    response = api.get(
        "/api/v1/discover/nearby",
        params={
            **OLIVAREZ_PLAZA,
            "category": "cafes",
            "radius_m": 1_000,
            "limit": 20,
        },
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
    assert place["provider_place_id"] == "nearby-place"
    assert place["app_category"] == "cafes"
    assert place["distance_meters"] == pytest.approx(500.0, abs=0.01)
    assert place["distance_meters"] != 9_999.0
    assert "categories" not in place

    call = fake_client.calls[0]
    assert call["categories"] == CATEGORY_PROVIDER_KEYS[AppCategory.CAFES]
    assert call["polygons"]
    assert call["name"] is None
    assert call["limit"] == 20
    assert call["bias"] == (
        OLIVAREZ_PLAZA["longitude"],
        OLIVAREZ_PLAZA["latitude"],
    )


def test_nearby_category_is_optional_and_uses_the_union(
    api: TestClient, fake_client: FakePlacesClient
) -> None:
    fake_client.places = (_place(categories=("commercial.shopping_mall",)),)

    response = api.get(
        "/api/v1/discover/nearby",
        params=OLIVAREZ_PLAZA,
    )

    assert response.status_code == 200
    assert response.json()["places"][0]["app_category"] == "shopping"
    assert fake_client.calls[0]["categories"] == provider_keys(None)


@pytest.mark.parametrize("category", list(AppCategory))
def test_nearby_accepts_each_app_category(
    api: TestClient,
    fake_client: FakePlacesClient,
    category: AppCategory,
) -> None:
    fake_client.places = (
        _place(categories=(CATEGORY_PROVIDER_KEYS[category][0],)),
    )

    response = api.get(
        "/api/v1/discover/nearby",
        params={**OLIVAREZ_PLAZA, "category": category.value},
    )

    assert response.status_code == 200
    assert response.json()["places"][0]["app_category"] == category.value
    assert fake_client.calls[0]["categories"] == CATEGORY_PROVIDER_KEYS[category]


@pytest.mark.parametrize(
    "params",
    [
        {"longitude": OLIVAREZ_PLAZA["longitude"]},
        {"latitude": OLIVAREZ_PLAZA["latitude"]},
        {**OLIVAREZ_PLAZA, "latitude": 91},
        {**OLIVAREZ_PLAZA, "longitude": 181},
        {**OLIVAREZ_PLAZA, "category": "not-a-category"},
        {**OLIVAREZ_PLAZA, "radius_m": 99},
        {**OLIVAREZ_PLAZA, "radius_m": 10_001},
        {**OLIVAREZ_PLAZA, "limit": 0},
        {**OLIVAREZ_PLAZA, "limit": 51},
    ],
)
def test_invalid_nearby_requests_do_not_call_the_provider(
    api: TestClient,
    fake_client: FakePlacesClient,
    params: dict[str, object],
) -> None:
    response = api.get("/api/v1/discover/nearby", params=params)

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "invalid_request"
    assert fake_client.calls == []


def test_nearby_rejects_an_out_of_scope_origin_without_calling_the_provider(
    api: TestClient, fake_client: FakePlacesClient
) -> None:
    response = api.get(
        "/api/v1/discover/nearby",
        params={**ALFONSO_CAVITE, "radius_m": 10_000},
    )

    assert response.status_code == 422
    body = response.json()
    assert body["error"]["code"] == "out_of_scope"
    assert body["error"]["details"]["supported_area"] == "Tagaytay City"
    assert fake_client.calls == []


def test_nearby_default_radius_is_one_kilometre(
    api: TestClient, fake_client: FakePlacesClient
) -> None:
    fake_client.places = (_place(distance_m=1_001),)

    response = api.get(
        "/api/v1/discover/nearby",
        params=OLIVAREZ_PLAZA,
    )

    assert response.status_code == 200
    assert response.json()["count"] == 0


def test_nearby_empty_results_are_a_200_empty_state(
    api: TestClient,
) -> None:
    response = api.get(
        "/api/v1/discover/nearby",
        params=OLIVAREZ_PLAZA,
    )

    assert response.status_code == 200
    assert response.json()["places"] == []
    assert response.json()["count"] == 0


@pytest.mark.parametrize("radius_m", [100, 10_000])
def test_nearby_accepts_radius_boundaries(
    api: TestClient, fake_client: FakePlacesClient, radius_m: int
) -> None:
    fake_client.places = (_place(),)

    response = api.get(
        "/api/v1/discover/nearby",
        params={**OLIVAREZ_PLAZA, "radius_m": radius_m},
    )

    assert response.status_code == 200


@pytest.mark.parametrize(
    ("code", "status_code"),
    [
        ("quota_exceeded", 429),
        ("provider_timeout", 504),
        ("provider_error", 502),
    ],
)
def test_nearby_provider_errors_use_the_envelope_without_provider_text(
    api: TestClient,
    fake_client: FakePlacesClient,
    code: str,
    status_code: int,
) -> None:
    fake_client.error = AppError(
        code=code,
        message="The place service is unavailable.",
        status_code=status_code,
    )

    response = api.get(
        "/api/v1/discover/nearby",
        params=OLIVAREZ_PLAZA,
    )

    assert response.status_code == status_code
    assert response.json()["error"]["code"] == code
    assert "Geoapify" not in response.text
