"""Unit tests for place search orchestration.

The service is tested with a recording fake client, so no provider code or network is involved.
"""

import asyncio
from typing import Any

import pytest

from api.content.loader import load_boundary
from api.core.errors import AppError
from api.integrations.geoapify import ProviderPlace
from api.schemas.place import AppCategory
from api.services.categories import CATEGORY_PROVIDER_KEYS, provider_keys
from api.services.places import search_places

OLIVAREZ_PLAZA = (14.1175347, 120.9619564)  # (latitude, longitude), inside
ALFONSO_CAVITE = (14.1380464, 120.8554205)  # outside Tagaytay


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
    name: str | None = "Somewhere",
    categories: tuple[str, ...] = (),
    address: str | None = "Some address",
) -> ProviderPlace:
    return ProviderPlace(
        provider_place_id=place_id,
        name=name,
        categories=categories,
        address=address,
        latitude=latitude,
        longitude=longitude,
        distance_meters=12.0,
    )


def _search(
    client: RecordingClient,
    *,
    name: str | None = "Picnic Grove",
    category: AppCategory | None = None,
    origin: tuple[float, float] | None = None,
    limit: int = 20,
):
    latitude, longitude = origin if origin is not None else (None, None)
    return asyncio.run(
        search_places(
            client=client,
            boundary=load_boundary(),
            name=name,
            category=category,
            latitude=latitude,
            longitude=longitude,
            limit=limit,
        )
    )


def test_normalizes_in_scope_places_and_drops_out_of_scope_ones() -> None:
    inside = _provider_place(
        place_id="inside",
        latitude=OLIVAREZ_PLAZA[0],
        longitude=OLIVAREZ_PLAZA[1],
        categories=("commercial.shopping_mall",),
    )
    outside = _provider_place(
        place_id="outside",
        latitude=ALFONSO_CAVITE[0],
        longitude=ALFONSO_CAVITE[1],
        categories=("catering.restaurant",),
    )
    client = RecordingClient((inside, outside))

    places = _search(client)

    assert [place.provider_place_id for place in places] == ["inside"]
    normalized = places[0]
    assert normalized.name == "Somewhere"
    assert normalized.app_category is AppCategory.SHOPPING
    assert normalized.address == "Some address"
    assert (normalized.latitude, normalized.longitude) == OLIVAREZ_PLAZA
    assert normalized.distance_meters == 12.0


def test_passes_mapped_categories_boundary_and_limit_to_the_client() -> None:
    client = RecordingClient()

    _search(client, category=AppCategory.CAFES, limit=5)

    assert client.called is not None
    assert client.called["categories"] == ("catering.cafe",)
    assert client.called["polygons"] == load_boundary().polygons
    assert client.called["name"] == "Picnic Grove"
    assert client.called["limit"] == 5
    assert client.called["bias"] is None


def test_origin_is_forwarded_as_longitude_latitude_bias_after_scope_check() -> None:
    client = RecordingClient()

    _search(client, origin=OLIVAREZ_PLAZA)

    assert client.called is not None
    assert client.called["bias"] == (120.9619564, 14.1175347)


def test_out_of_scope_origin_fails_before_calling_the_provider() -> None:
    client = RecordingClient()

    with pytest.raises(AppError) as exc_info:
        _search(client, origin=ALFONSO_CAVITE)

    assert exc_info.value.code == "out_of_scope"
    assert client.called is None


def test_explicit_category_wins_over_reverse_mapping() -> None:
    place = _provider_place(
        place_id="inside",
        latitude=OLIVAREZ_PLAZA[0],
        longitude=OLIVAREZ_PLAZA[1],
        categories=("catering.restaurant",),
    )

    places = _search(RecordingClient((place,)), category=AppCategory.SCENIC_SPOTS)

    assert places[0].app_category is AppCategory.SCENIC_SPOTS


def test_no_results_is_an_empty_tuple() -> None:
    assert _search(RecordingClient()) == ()


def test_unnamed_place_falls_back_to_address() -> None:
    place = _provider_place(
        place_id="inside",
        latitude=OLIVAREZ_PLAZA[0],
        longitude=OLIVAREZ_PLAZA[1],
        name=None,
        address="Tagaytay, Cavite",
    )

    places = _search(RecordingClient((place,)))

    assert places[0].name == "Tagaytay, Cavite"


@pytest.mark.parametrize("category", list(AppCategory))
def test_category_only_search_forwards_that_categorys_provider_keys(
    category: AppCategory,
) -> None:
    client = RecordingClient()

    _search(client, name=None, category=category)

    assert client.called is not None
    assert client.called["categories"] == CATEGORY_PROVIDER_KEYS[category]
    assert client.called["name"] is None


def test_name_only_search_uses_the_union_of_mapped_provider_keys() -> None:
    client = RecordingClient()

    _search(client, name="Picnic Grove", category=None)

    assert client.called is not None
    assert client.called["categories"] == provider_keys(None)
    assert client.called["name"] == "Picnic Grove"


def test_combined_name_and_category_forwards_both_filters() -> None:
    client = RecordingClient()

    _search(client, name="Plaza", category=AppCategory.SHOPPING)

    assert client.called is not None
    assert client.called["categories"] == provider_keys(AppCategory.SHOPPING)
    assert client.called["name"] == "Plaza"


def test_name_only_search_without_provider_categories_has_no_app_category() -> None:
    place = _provider_place(
        place_id="inside",
        latitude=OLIVAREZ_PLAZA[0],
        longitude=OLIVAREZ_PLAZA[1],
        categories=(),
    )

    places = _search(RecordingClient((place,)), name="Somewhere", category=None)

    assert places[0].app_category is None


def test_unknown_provider_categories_do_not_invent_an_app_category() -> None:
    place = _provider_place(
        place_id="inside",
        latitude=OLIVAREZ_PLAZA[0],
        longitude=OLIVAREZ_PLAZA[1],
        categories=("building.yes", "something.unmapped"),
    )

    places = _search(RecordingClient((place,)), name="Somewhere", category=None)

    assert places[0].app_category is None


def test_requested_category_is_used_when_provider_categories_are_missing() -> None:
    place = _provider_place(
        place_id="inside",
        latitude=OLIVAREZ_PLAZA[0],
        longitude=OLIVAREZ_PLAZA[1],
        categories=(),
    )

    places = _search(
        RecordingClient((place,)), name=None, category=AppCategory.CAFES
    )

    assert places[0].app_category is AppCategory.CAFES
