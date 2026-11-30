"""Unit tests for nearby discovery orchestration.

The service is tested with a recording fake provider client, so no network or credential is used.
Origin/place scope, radius, category membership, distance, and ordering are all local rules.
"""

import asyncio
from math import degrees, inf
from typing import Any

import pytest

from api.content.loader import load_boundary
from api.core.errors import AppError
from api.integrations.geoapify import ProviderPlace
from api.schemas.place import AppCategory
from api.services.categories import CATEGORY_PROVIDER_KEYS, provider_keys
from api.services.places import discover_nearby
from api.utils.geo import EARTH_RADIUS_METERS, haversine_distance_meters

OLIVAREZ_PLAZA = (14.1175347, 120.9619564)  # (latitude, longitude), inside
PICNIC_GROVE = (14.1247707, 120.9986630)  # inside
TALISAY = (14.0936564, 121.0205863)  # outside Tagaytay


def _north(latitude: float, distance_m: float) -> float:
    """A latitude exactly ``distance_m`` north on the same longitude."""
    return latitude + degrees(distance_m / EARTH_RADIUS_METERS)


class RecordingClient:
    def __init__(self, places: tuple[ProviderPlace, ...] = ()) -> None:
        self.places = places
        self.called: dict[str, Any] | None = None

    async def search_places(self, **kwargs: Any) -> tuple[ProviderPlace, ...]:
        self.called = kwargs
        return self.places


def _provider_place(
    *,
    place_id: str,
    latitude: float,
    longitude: float,
    categories: tuple[str, ...] = ("catering.cafe",),
    name: str | None = "Somewhere",
    address: str | None = "Some address",
) -> ProviderPlace:
    return ProviderPlace(
        provider_place_id=place_id,
        name=name,
        categories=categories,
        address=address,
        latitude=latitude,
        longitude=longitude,
        # Deliberately wrong: nearby must not trust the provider's distance field.
        distance_meters=9_999.0,
    )


def _nearby(
    client: RecordingClient,
    *,
    origin: tuple[float, float] = OLIVAREZ_PLAZA,
    category: AppCategory | None = None,
    radius_m: int = 1_000,
    limit: int = 20,
):
    return asyncio.run(
        discover_nearby(
            client=client,
            boundary=load_boundary(),
            latitude=origin[0],
            longitude=origin[1],
            category=category,
            radius_m=radius_m,
            limit=limit,
        )
    )


def test_nearby_returns_normalized_places_sorted_by_computed_distance() -> None:
    origin_latitude, origin_longitude = OLIVAREZ_PLAZA
    far = _provider_place(
        place_id="far",
        latitude=_north(origin_latitude, 1_500),
        longitude=origin_longitude,
    )
    close = _provider_place(
        place_id="close",
        latitude=_north(origin_latitude, 500),
        longitude=origin_longitude,
    )
    at_origin = _provider_place(
        place_id="origin",
        latitude=origin_latitude,
        longitude=origin_longitude,
    )

    places = _nearby(
        RecordingClient((far, close, at_origin)), radius_m=2_000
    )

    assert [place.provider_place_id for place in places] == [
        "origin",
        "close",
        "far",
    ]
    assert places[0].distance_meters == pytest.approx(0.0, abs=0.001)
    assert places[1].distance_meters == pytest.approx(500.0, abs=0.001)
    assert places[2].distance_meters == pytest.approx(1_500.0, abs=0.001)
    assert places[1].distance_meters != 9_999.0
    assert places[1].app_category is AppCategory.CAFES
    assert places[1].name == "Somewhere"
    assert places[1].address == "Some address"


def test_nearby_reuses_polygon_filter_and_proximity_bias() -> None:
    client = RecordingClient()

    _nearby(client, category=AppCategory.CAFES, limit=7)

    assert client.called is not None
    assert client.called["categories"] == CATEGORY_PROVIDER_KEYS[AppCategory.CAFES]
    assert client.called["polygons"] == load_boundary().polygons
    assert client.called["name"] is None
    assert client.called["limit"] == 7
    assert client.called["bias"] == (OLIVAREZ_PLAZA[1], OLIVAREZ_PLAZA[0])


def test_nearby_without_a_category_uses_the_union_of_mapped_keys() -> None:
    client = RecordingClient()

    _nearby(client)

    assert client.called is not None
    assert client.called["categories"] == provider_keys(None)


@pytest.mark.parametrize("category", list(AppCategory))
def test_nearby_forwards_each_categories_verified_provider_keys(
    category: AppCategory,
) -> None:
    client = RecordingClient()

    _nearby(client, category=category)

    assert client.called is not None
    assert client.called["categories"] == CATEGORY_PROVIDER_KEYS[category]


def test_nearby_rejects_an_out_of_scope_origin_before_calling_provider() -> None:
    client = RecordingClient()

    with pytest.raises(AppError) as raised:
        _nearby(client, origin=TALISAY, radius_m=10_000)

    assert raised.value.code == "out_of_scope"
    assert client.called is None


def test_nearby_drops_an_out_of_scope_place_that_is_within_the_radius() -> None:
    place = _provider_place(
        place_id="talisay",
        latitude=TALISAY[0],
        longitude=TALISAY[1],
    )
    distance = haversine_distance_meters(
        latitude1=PICNIC_GROVE[0],
        longitude1=PICNIC_GROVE[1],
        latitude2=TALISAY[0],
        longitude2=TALISAY[1],
    )
    assert distance < 5_000

    places = _nearby(
        RecordingClient((place,)), origin=PICNIC_GROVE, radius_m=5_000
    )

    assert places == ()


def test_nearby_drops_a_place_outside_the_radius() -> None:
    place = _provider_place(
        place_id="too-far",
        latitude=_north(OLIVAREZ_PLAZA[0], 1_001),
        longitude=OLIVAREZ_PLAZA[1],
    )

    assert _nearby(RecordingClient((place,)), radius_m=1_000) == ()


def test_nearby_includes_a_place_exactly_on_the_radius_boundary() -> None:
    place = _provider_place(
        place_id="boundary",
        latitude=_north(OLIVAREZ_PLAZA[0], 1_000),
        longitude=OLIVAREZ_PLAZA[1],
    )

    places = _nearby(RecordingClient((place,)), radius_m=1_000)

    assert [candidate.provider_place_id for candidate in places] == ["boundary"]
    assert places[0].distance_meters == pytest.approx(1_000.0, abs=0.01)


def test_nearby_drops_invalid_provider_coordinates() -> None:
    latitude, longitude = OLIVAREZ_PLAZA
    valid = _provider_place(
        place_id="valid",
        latitude=_north(latitude, 100),
        longitude=longitude,
    )
    invalid = [
        _provider_place(
            place_id="nan-latitude",
            latitude=float("nan"),
            longitude=longitude,
        ),
        _provider_place(
            place_id="infinite-longitude",
            latitude=latitude,
            longitude=inf,
        ),
        _provider_place(
            place_id="latitude-out-of-range",
            latitude=91,
            longitude=longitude,
        ),
        _provider_place(
            place_id="longitude-out-of-range",
            latitude=latitude,
            longitude=181,
        ),
    ]

    places = _nearby(RecordingClient((*invalid, valid)))

    assert [place.provider_place_id for place in places] == ["valid"]


@pytest.mark.parametrize(
    "provider_categories",
    [("commercial.shopping_mall",), ()],
)
def test_nearby_drops_a_place_that_does_not_match_the_requested_category(
    provider_categories: tuple[str, ...],
) -> None:
    place = _provider_place(
        place_id="shop",
        latitude=_north(OLIVAREZ_PLAZA[0], 100),
        longitude=OLIVAREZ_PLAZA[1],
        categories=provider_categories,
    )

    assert _nearby(RecordingClient((place,)), category=AppCategory.CAFES) == ()


def test_nearby_category_matching_is_not_reverse_mapping_precedence() -> None:
    place = _provider_place(
        place_id="coffee-shop",
        latitude=_north(OLIVAREZ_PLAZA[0], 100),
        longitude=OLIVAREZ_PLAZA[1],
        categories=("catering.cafe.coffee_shop",),
    )

    places = _nearby(
        RecordingClient((place,)), category=AppCategory.STUDY_SPOTS
    )

    assert len(places) == 1
    assert places[0].app_category is AppCategory.STUDY_SPOTS


@pytest.mark.parametrize(
    "provider_categories",
    [("building.yes",), ()],
)
def test_nearby_without_a_category_drops_unmapped_provider_categories(
    provider_categories: tuple[str, ...],
) -> None:
    place = _provider_place(
        place_id="unmapped",
        latitude=_north(OLIVAREZ_PLAZA[0], 100),
        longitude=OLIVAREZ_PLAZA[1],
        categories=provider_categories,
    )

    assert _nearby(RecordingClient((place,))) == ()


def test_nearby_sorts_equidistant_places_by_provider_id() -> None:
    latitude = _north(OLIVAREZ_PLAZA[0], 500)
    first = _provider_place(
        place_id="a-place",
        latitude=latitude,
        longitude=OLIVAREZ_PLAZA[1],
    )
    second = _provider_place(
        place_id="b-place",
        latitude=latitude,
        longitude=OLIVAREZ_PLAZA[1],
    )

    places = _nearby(RecordingClient((second, first)))

    assert [place.provider_place_id for place in places] == [
        "a-place",
        "b-place",
    ]


def test_nearby_applies_the_limit_after_local_filtering() -> None:
    latitude = OLIVAREZ_PLAZA[0]
    longitude = OLIVAREZ_PLAZA[1]
    candidates = tuple(
        _provider_place(
            place_id=f"place-{index}",
            latitude=_north(latitude, index * 100),
            longitude=longitude,
        )
        for index in range(1, 4)
    )

    places = _nearby(RecordingClient(candidates), limit=2)

    assert [place.provider_place_id for place in places] == [
        "place-1",
        "place-2",
    ]


def test_nearby_no_results_is_an_empty_tuple() -> None:
    assert _nearby(RecordingClient()) == ()
