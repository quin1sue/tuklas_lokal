"""Unit tests for deterministic Identify ranking and outcome rules."""

from api.schemas.identify import (
    IdentifyOutcome,
    ImageClues,
    PlaceType,
)
from api.schemas.place import AppCategory, PlaceSummary
from api.services.identify import (
    RankedCandidate,
    build_search_queries,
    choose_outcome,
    rank_candidates,
)


def _place(
    place_id: str,
    name: str,
    *,
    category: AppCategory | None = None,
    address: str | None = "Tagaytay",
) -> PlaceSummary:
    return PlaceSummary(
        provider_place_id=place_id,
        name=name,
        app_category=category,
        address=address,
        latitude=14.11,
        longitude=120.96,
        distance_meters=None,
    )


def test_exact_visible_name_returns_a_single_matched_candidate() -> None:
    clues = ImageClues(
        visible_name="Balay Dako",
        place_type=PlaceType.RESTAURANT,
        search_keywords=["Balay Dako"],
    )
    places = (
        _place("place-balay", "Balay Dako", category=AppCategory.FOOD),
        _place("place-other", "Another Restaurant", category=AppCategory.FOOD),
    )

    ranked = rank_candidates(clues=clues, places=places)
    outcome, selected = choose_outcome(ranked)

    assert outcome is IdentifyOutcome.MATCHED
    assert len(selected) == 1
    assert selected[0].place.provider_place_id == "place-balay"
    assert "Visible name exactly matches the provider place name." in selected[0].reasons


def test_ambiguous_candidates_are_possible_matches_not_a_false_single_match() -> None:
    clues = ImageClues(
        visible_name="Cafe",
        place_type=PlaceType.CAFE,
        search_keywords=["Cafe"],
    )
    places = (
        _place("place-a", "Cafe", category=AppCategory.CAFES),
        _place("place-b", "Cafe", category=AppCategory.CAFES),
    )

    ranked = rank_candidates(clues=clues, places=places)
    outcome, selected = choose_outcome(ranked)

    assert outcome is IdentifyOutcome.POSSIBLE_MATCHES
    assert {match.place.provider_place_id for match in selected} == {
        "place-a",
        "place-b",
    }


def test_generic_single_word_name_never_triggers_a_strong_match() -> None:
    clues = ImageClues(visible_name="Cafe", place_type=PlaceType.CAFE)
    places = (_place("place-a", "Cafe", category=AppCategory.CAFES),)

    ranked = rank_candidates(clues=clues, places=places)
    outcome, _ = choose_outcome(ranked)

    assert outcome is IdentifyOutcome.POSSIBLE_MATCHES


def test_no_candidates_is_no_matches() -> None:
    outcome, selected = choose_outcome(())

    assert outcome is IdentifyOutcome.NO_MATCHES
    assert selected == ()


def test_close_second_candidate_prevents_a_single_match() -> None:
    clues = ImageClues(
        visible_name="Balay Dako",
        place_type=PlaceType.RESTAURANT,
        search_keywords=["Balay Dako"],
    )
    places = (
        _place("place-a", "Balay Dako", category=AppCategory.FOOD),
        _place("place-b", "Balay Dako", category=AppCategory.FOOD),
    )

    ranked = rank_candidates(clues=clues, places=places)
    outcome, selected = choose_outcome(ranked)

    assert outcome is IdentifyOutcome.POSSIBLE_MATCHES
    assert len(selected) == 2


def test_ranking_is_deterministic_when_scores_are_equal() -> None:
    clues = ImageClues(visible_name="Unrelated", search_keywords=["coffee"])
    places = (
        _place("provider-z", "Coffee Stop"),
        _place("provider-a", "Coffee Stop"),
    )

    ranked = rank_candidates(clues=clues, places=places)

    assert [item.place.provider_place_id for item in ranked] == [
        "provider-a",
        "provider-z",
    ]


def test_limit_is_applied_to_possible_matches() -> None:
    ranked = tuple(
        RankedCandidate(
            place=_place(f"place-{index}", f"Place {index}"),
            score=10,
            reasons=("Found from the extracted search clue.",),
            strong_name=False,
        )
        for index in range(8)
    )

    outcome, selected = choose_outcome(ranked)

    assert outcome is IdentifyOutcome.POSSIBLE_MATCHES
    assert len(selected) == 5


def test_search_queries_prefer_visible_name_and_are_capped_at_two() -> None:
    clues = ImageClues(
        visible_name="Balay Dako",
        visible_text=["Tagaytay"],
        place_type=PlaceType.RESTAURANT,
        search_keywords=["Balay Dako", "Tagaytay restaurant", "bulalo"],
    )

    queries = build_search_queries(clues)

    assert len(queries) == 2
    assert queries[0].name == "Balay Dako"
    assert queries[0].category is None
    assert queries[1].name == "Tagaytay restaurant"


def test_category_query_is_used_when_no_visible_name_exists() -> None:
    clues = ImageClues(
        place_type=PlaceType.CAFE,
        search_keywords=["coffee shop"],
    )

    queries = build_search_queries(clues)

    assert queries[0].category is AppCategory.CAFES
    assert queries[0].name is None
    assert queries[1].name == "coffee shop"
