"""App category → Geoapify category keys.

Every provider key below is present in Geoapify's published ``PlaceCategory`` enum (833 keys,
verified 2026-11-30 against
https://apidocs.geoapify.com/assets/openapi/specs/places/places-api-openapi-specs.json). Keep this
mapping explicit: our API contract must not accept arbitrary provider keys, and a key change should
be a deliberate, tested edit rather than silently broadening a search.

Geoapify categories are hierarchical: querying a parent includes its children. We therefore choose
between a broad parent for recall (``natural``, ``catering.cafe``) and a narrow leaf for precision
(``natural.mountain.peak``, ``catering.cafe.coffee_shop``) per app category.

The taxonomy is provisional (``docs/DECISIONS.md`` D-018); adjust it here when the final product
taxonomy is agreed.
"""

from api.schemas.place import AppCategory

CATEGORY_PROVIDER_KEYS: dict[AppCategory, tuple[str, ...]] = {
    # Restaurants cover cuisine children; food courts are a separate top-level catering key.
    AppCategory.FOOD: (
        "catering.restaurant",
        "catering.fast_food",
        "catering.food_court",
    ),
    # The parent includes coffee shops, tea houses, dessert shops, and similar cafe formats.
    AppCategory.CAFES: ("catering.cafe",),
    # Specific categories come before broad ones: the reverse mapping takes the first match, so a
    # peak tagged ``natural.mountain.peak`` must be scenic rather than the generic ``natural``.
    AppCategory.SCENIC_SPOTS: (
        "tourism.attraction.viewpoint",
        "natural.mountain.peak",
        "natural.mountain.volcano",
    ),
    # ``natural`` is deliberately broad: forests, water, mountains, caves, and protected areas all
    # belong in a nature browse. It is still bounded to Tagaytay by the provider filter and the
    # local point-in-polygon check.
    AppCategory.NATURE: ("natural", "leisure.park"),
    # Malls and markets alone missed the everyday and tourist shopping Tagaytay actually has:
    # supermarkets, department stores, and souvenir/pasalubong shops.
    AppCategory.SHOPPING: (
        "commercial.shopping_mall",
        "commercial.marketplace",
        "commercial.department_store",
        "commercial.supermarket",
        "commercial.gift_and_souvenir",
    ),
    # OSM does not always file museums, zoos, and theme parks under ``tourism``. Include the
    # entertainment keys that are visitor attractions; social venues stay in ``HANGOUT`` below.
    AppCategory.ATTRACTIONS: (
        "tourism.attraction",
        "tourism.sights",
        "entertainment.museum",
        "entertainment.zoo",
        "entertainment.theme_park",
        "entertainment.water_park",
        "entertainment.culture",
    ),
    # Deliberately narrow: a library or a coffee shop is a plausible study spot, but every cafe or
    # every school is not. The coffee-shop leaf avoids labelling the whole cafe parent as study.
    AppCategory.STUDY_SPOTS: ("education.library", "catering.cafe.coffee_shop"),
    # Bars and pubs are social venues. Cinemas, arcades, and bowling are hangouts; theatres,
    # galleries, and arts centres moved to attractions because they are cultural sights.
    AppCategory.HANGOUT: (
        "catering.bar",
        "catering.pub",
        "entertainment.cinema",
        "entertainment.amusement_arcade",
        "entertainment.bowling_alley",
    ),
}


def provider_keys(category: AppCategory | None) -> tuple[str, ...]:
    """Return one category's provider keys, or every mapped key for an unfiltered query."""
    if category is not None:
        return CATEGORY_PROVIDER_KEYS[category]

    seen: dict[str, None] = {}
    for keys in CATEGORY_PROVIDER_KEYS.values():
        for key in keys:
            seen.setdefault(key, None)
    return tuple(seen)


def _matches(provider_category: str, key: str) -> bool:
    """Geoapify categories are hierarchical: a parent key covers its child keys."""
    return provider_category == key or provider_category.startswith(f"{key}.")


def matches_app_category(
    provider_categories: tuple[str, ...], category: AppCategory
) -> bool:
    """Return whether any provider tag matches one of the category's mapped keys."""
    return any(
        _matches(provider_category, key)
        for provider_category in provider_categories
        for key in CATEGORY_PROVIDER_KEYS[category]
    )


def app_category_for(provider_categories: tuple[str, ...]) -> AppCategory | None:
    """Best-effort reverse mapping from a provider category list to one app category.

    The first app category in declaration order wins, so a place tagged both ``catering.cafe`` and
    ``tourism.attraction`` is reported as cafes. This is display metadata, not a filter: the search
    itself is already constrained by the requested category or the union of all mapped keys. Use
    :func:`matches_app_category` when the question is whether a place belongs to a requested
    category, because reverse mapping deliberately picks only one display category.
    """
    for app_category, keys in CATEGORY_PROVIDER_KEYS.items():
        if any(
            _matches(provider_category, key)
            for provider_category in provider_categories
            for key in keys
        ):
            return app_category
    return None
