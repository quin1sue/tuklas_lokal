"""Service tests for the AI identification workflow with fake provider data."""

import asyncio
from typing import Any

import pytest

from api.content.loader import load_boundary
from api.core.errors import AppError
from api.integrations.geoapify import ProviderPlace
from api.schemas.identify import IdentifyOutcome, ImageClues, PlaceType
from api.services.identify import identify_places

INSIDE = (14.1175347, 120.9619564)
OUTSIDE = (14.1380464, 120.8554205)


def _provider_place(
    *,
    place_id: str,
    name: str,
    coordinate: tuple[float, float] = INSIDE,
    categories: tuple[str, ...] = ("catering.restaurant",),
) -> ProviderPlace:
    latitude, longitude = coordinate
    return ProviderPlace(
        provider_place_id=place_id,
        name=name,
        categories=categories,
        address="Tagaytay, Cavite",
        latitude=latitude,
        longitude=longitude,
        distance_meters=None,
    )


class QueuePlacesClient:
    def __init__(
        self,
        responses: list[tuple[ProviderPlace, ...]] | None = None,
        *,
        error: AppError | None = None,
    ) -> None:
        self.responses = list(responses or [])
        self.error = error
        self.calls: list[dict[str, Any]] = []

    async def search_places(self, **kwargs: Any) -> tuple[ProviderPlace, ...]:
        self.calls.append(kwargs)
        if self.error is not None:
            raise self.error
        return self.responses.pop(0) if self.responses else ()


def _identify(clues: ImageClues, client: QueuePlacesClient):
    return asyncio.run(
        identify_places(
            clues=clues,
            client=client,
            boundary=load_boundary(),
        )
    )


def test_deduplicates_candidates_across_bounded_search_queries() -> None:
    place = _provider_place(place_id="place-balay", name="Balay Dako")
    client = QueuePlacesClient([(place,), (place,)])

    response = _identify(
        ImageClues(
            visible_name="Balay Dako",
            visible_text=["Tagaytay"],
            place_type=PlaceType.RESTAURANT,
            search_keywords=["Balay Dako"],
        ),
        client,
    )

    assert len(client.calls) == 2
    assert all(call["limit"] == 10 for call in client.calls)
    assert response.outcome is IdentifyOutcome.MATCHED
    assert len(response.matches) == 1
    assert response.matches[0].place.provider_place_id == "place-balay"


def test_out_of_boundary_candidates_are_never_returned() -> None:
    outside = _provider_place(
        place_id="place-outside",
        name="Balay Dako Outside",
        coordinate=OUTSIDE,
    )
    client = QueuePlacesClient([(outside,), ()])

    response = _identify(
        ImageClues(
            visible_name="Balay Dako",
            visible_text=["Tagaytay"],
            search_keywords=["Balay Dako"],
        ),
        client,
    )

    assert response.outcome is IdentifyOutcome.NO_MATCHES
    assert response.matches == []


def test_unusable_clues_skip_the_provider_entirely() -> None:
    client = QueuePlacesClient()

    response = _identify(
        ImageClues(visual_clues=["a red door"], place_type=PlaceType.UNKNOWN),
        client,
    )

    assert response.outcome is IdentifyOutcome.INSUFFICIENT_EVIDENCE
    assert response.matches == []
    assert client.calls == []


def test_category_clue_can_search_without_a_visible_name() -> None:
    cafe = _provider_place(
        place_id="place-cafe",
        name="Example Cafe",
        categories=("catering.cafe",),
    )
    client = QueuePlacesClient([(cafe,), ()])

    response = _identify(
        ImageClues(place_type=PlaceType.CAFE, search_keywords=["coffee shop"]),
        client,
    )

    assert client.calls[0]["categories"] == ("catering.cafe",)
    assert client.calls[0]["name"] is None
    assert response.outcome is IdentifyOutcome.POSSIBLE_MATCHES


def test_no_candidates_is_an_honest_no_matches_response() -> None:
    client = QueuePlacesClient([(), ()])

    response = _identify(
        ImageClues(
            visible_name="Balay Dako",
            visible_text=["Tagaytay"],
            search_keywords=["Balay Dako"],
        ),
        client,
    )

    assert response.outcome is IdentifyOutcome.NO_MATCHES
    assert response.matches == []
    assert response.attribution == [
        "© OpenStreetMap contributors",
        "Powered by Geoapify",
    ]


def test_provider_error_is_not_masked_as_no_matches() -> None:
    client = QueuePlacesClient(
        error=AppError(
            code="provider_error",
            message="Place search is temporarily unavailable.",
            status_code=502,
        )
    )

    with pytest.raises(AppError) as exc_info:
        _identify(ImageClues(visible_name="Balay Dako"), client)

    assert exc_info.value.code == "provider_error"
