"""Unit tests for the app category ↔ Geoapify key mapping.

The expected tuples are the contract of this slice. Every provider key was checked against
Geoapify's published ``PlaceCategory`` enum on 2026-11-30 (833 keys).
"""

import pytest

from api.schemas.place import AppCategory
from api.services.categories import (
    CATEGORY_PROVIDER_KEYS,
    app_category_for,
    matches_app_category,
    provider_keys,
)

EXPECTED_PROVIDER_KEYS: dict[AppCategory, tuple[str, ...]] = {
    AppCategory.FOOD: (
        "catering.restaurant",
        "catering.fast_food",
        "catering.food_court",
    ),
    AppCategory.CAFES: ("catering.cafe",),
    AppCategory.SCENIC_SPOTS: (
        "tourism.attraction.viewpoint",
        "natural.mountain.peak",
        "natural.mountain.volcano",
    ),
    AppCategory.NATURE: ("natural", "leisure.park"),
    AppCategory.SHOPPING: (
        "commercial.shopping_mall",
        "commercial.marketplace",
        "commercial.department_store",
        "commercial.supermarket",
        "commercial.gift_and_souvenir",
    ),
    AppCategory.ATTRACTIONS: (
        "tourism.attraction",
        "tourism.sights",
        "entertainment.museum",
        "entertainment.zoo",
        "entertainment.theme_park",
        "entertainment.water_park",
        "entertainment.culture",
    ),
    AppCategory.STUDY_SPOTS: (
        "education.library",
        "catering.cafe.coffee_shop",
    ),
    AppCategory.HANGOUT: (
        "catering.bar",
        "catering.pub",
        "entertainment.cinema",
        "entertainment.amusement_arcade",
        "entertainment.bowling_alley",
    ),
}


def test_mapping_covers_every_app_category() -> None:
    assert set(CATEGORY_PROVIDER_KEYS) == set(AppCategory)
    assert all(keys for keys in CATEGORY_PROVIDER_KEYS.values())


@pytest.mark.parametrize(
    ("category", "expected"),
    list(EXPECTED_PROVIDER_KEYS.items()),
    ids=[category.value for category in EXPECTED_PROVIDER_KEYS],
)
def test_each_app_category_uses_its_verified_provider_keys(
    category: AppCategory, expected: tuple[str, ...]
) -> None:
    assert provider_keys(category) == expected


@pytest.mark.parametrize("category", list(AppCategory))
def test_provider_keys_are_well_formed_and_unique_per_category(
    category: AppCategory,
) -> None:
    keys = CATEGORY_PROVIDER_KEYS[category]
    assert len(keys) == len(set(keys))
    assert all(key == key.lower() for key in keys)
    assert all(key.strip() == key for key in keys)
    assert all(all(part for part in key.split(".")) for key in keys)
    assert all(" " not in key for key in keys)


def test_composite_categories_use_multiple_provider_keys() -> None:
    assert len(provider_keys(AppCategory.FOOD)) > 1
    assert len(provider_keys(AppCategory.SHOPPING)) > 1
    assert len(provider_keys(AppCategory.ATTRACTIONS)) > 1
    assert len(provider_keys(AppCategory.HANGOUT)) > 1


def test_name_only_search_uses_the_union_without_duplicates() -> None:
    keys = provider_keys(None)

    assert len(keys) == len(set(keys))
    assert keys == tuple(
        dict.fromkeys(
            key for keys in CATEGORY_PROVIDER_KEYS.values() for key in keys
        )
    )
    assert all(key in keys for keys in CATEGORY_PROVIDER_KEYS.values() for key in keys)


@pytest.mark.parametrize(
    ("provider_category", "expected"),
    [
        ("catering.restaurant", AppCategory.FOOD),
        ("catering.restaurant.filipino", AppCategory.FOOD),
        ("catering.food_court", AppCategory.FOOD),
        ("catering.cafe", AppCategory.CAFES),
        ("catering.cafe.coffee_shop", AppCategory.CAFES),
        ("natural.mountain.peak", AppCategory.SCENIC_SPOTS),
        ("natural.forest", AppCategory.NATURE),
        ("leisure.park.garden", AppCategory.NATURE),
        ("commercial.gift_and_souvenir", AppCategory.SHOPPING),
        ("tourism.sights.place_of_worship.church", AppCategory.ATTRACTIONS),
        ("entertainment.museum", AppCategory.ATTRACTIONS),
        ("entertainment.culture.gallery", AppCategory.ATTRACTIONS),
        ("education.library", AppCategory.STUDY_SPOTS),
        ("entertainment.cinema", AppCategory.HANGOUT),
    ],
)
def test_reverse_mapping_uses_hierarchical_matches(
    provider_category: str, expected: AppCategory
) -> None:
    assert app_category_for((provider_category,)) is expected


@pytest.mark.parametrize(
    "provider_categories",
    [
        ("something.unmapped",),
        ("building.yes", "wheelchair.yes"),
        (),
    ],
)
def test_unknown_or_missing_provider_categories_have_no_app_category(
    provider_categories: tuple[str, ...],
) -> None:
    assert app_category_for(provider_categories) is None


def test_multiple_provider_categories_can_share_one_app_category() -> None:
    assert (
        app_category_for(
            ("commercial.shopping_mall", "commercial.gift_and_souvenir")
        )
        is AppCategory.SHOPPING
    )
    assert (
        app_category_for(("tourism.sights", "entertainment.museum"))
        is AppCategory.ATTRACTIONS
    )


def test_specific_scenic_category_precedes_broad_nature() -> None:
    assert (
        app_category_for(("natural.forest", "natural.mountain.peak"))
        is AppCategory.SCENIC_SPOTS
    )


def test_scenic_viewpoint_precedes_attractions_parent() -> None:
    assert (
        app_category_for(("tourism.attraction", "tourism.attraction.viewpoint"))
        is AppCategory.SCENIC_SPOTS
    )


def test_cafes_precede_study_spots_for_a_coffee_shop() -> None:
    assert (
        app_category_for(("catering.cafe.coffee_shop",)) is AppCategory.CAFES
    )


def test_culture_is_an_attraction_but_cinema_is_a_hangout() -> None:
    assert app_category_for(("entertainment.culture",)) is AppCategory.ATTRACTIONS
    assert app_category_for(("entertainment.cinema",)) is AppCategory.HANGOUT


def test_matches_app_category_uses_the_requested_categorys_keys() -> None:
    assert (
        matches_app_category(("catering.cafe.coffee_shop",), AppCategory.STUDY_SPOTS)
        is True
    )
    assert (
        matches_app_category(("commercial.shopping_mall",), AppCategory.SHOPPING)
        is True
    )
    assert (
        matches_app_category(("natural.forest",), AppCategory.NATURE) is True
    )
    assert (
        matches_app_category(("catering.cafe",), AppCategory.STUDY_SPOTS) is False
    )
    assert matches_app_category((), AppCategory.CAFES) is False


def test_matches_app_category_does_not_use_reverse_mapping_precedence() -> None:
    # Reverse mapping would display this coffee shop as cafes, but it is a valid study-spot match.
    categories = ("catering.cafe.coffee_shop",)

    assert app_category_for(categories) is AppCategory.CAFES
    assert matches_app_category(categories, AppCategory.STUDY_SPOTS) is True
