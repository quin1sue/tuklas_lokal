"""Place search and nearby discovery orchestration.

The service owns the product rules: reject an out-of-scope origin before spending provider credits,
choose which provider categories to query, and drop any returned place that our own boundary check
rejects. The provider's polygon filter is an optimization; this local check is the contract. Nearby
discovery additionally owns the radius, distance calculation, and nearest-first ordering.
"""

import logging
from typing import Protocol

from api.content.loader import Boundary
from api.integrations.geoapify import PolygonCoordinates, ProviderPlace
from api.schemas.place import AppCategory, NearbyPlace, PlaceSummary
from api.services.categories import (
    app_category_for,
    matches_app_category,
    provider_keys,
)
from api.services.scope import ensure_in_scope, is_in_scope
from api.utils.geo import haversine_distance_meters, is_valid_coordinate

logger = logging.getLogger(__name__)

PLACE_ATTRIBUTION = ("© OpenStreetMap contributors", "Powered by Geoapify")
# Absorb sub-meter floating-point/coordinate-rounding noise at an exact radius boundary.
NEARBY_RADIUS_TOLERANCE_METERS = 0.5


class PlacesSearchClient(Protocol):
    """The provider capability the service needs, so tests can inject a fake."""

    async def search_places(
        self,
        *,
        categories: tuple[str, ...],
        polygons: tuple[PolygonCoordinates, ...],
        name: str | None,
        limit: int,
        bias: tuple[float, float] | None,
    ) -> tuple[ProviderPlace, ...]: ...


async def search_places(
    *,
    client: PlacesSearchClient,
    boundary: Boundary,
    name: str | None,
    category: AppCategory | None,
    latitude: float | None,
    longitude: float | None,
    limit: int,
) -> tuple[PlaceSummary, ...]:
    """Search inside the supported area and return normalized, in-scope places.

    ``latitude`` and ``longitude`` are optional together. When present they are checked with
    ``ensure_in_scope`` (raising ``out_of_scope``) and used as a proximity bias for ranking; they are
    never presented as the city boundary.
    """
    if latitude is not None and longitude is not None:
        ensure_in_scope(boundary, latitude=latitude, longitude=longitude)

    candidates = await client.search_places(
        categories=provider_keys(category),
        polygons=boundary.polygons,
        name=name,
        limit=limit,
        bias=(longitude, latitude)
        if latitude is not None and longitude is not None
        else None,
    )

    places: list[PlaceSummary] = []
    dropped = 0
    for candidate in candidates:
        if not is_in_scope(
            boundary,
            latitude=candidate.latitude,
            longitude=candidate.longitude,
        ):
            dropped += 1
            continue
        places.append(
            PlaceSummary(
                provider_place_id=candidate.provider_place_id,
                name=candidate.name or candidate.address or "Unnamed place",
                app_category=category or app_category_for(candidate.categories),
                address=candidate.address,
                latitude=candidate.latitude,
                longitude=candidate.longitude,
                distance_meters=candidate.distance_meters,
            )
        )

    if dropped:
        logger.warning(
            "Dropped %d provider place(s) outside %s", dropped, boundary.name
        )
    return tuple(places)


async def discover_nearby(
    *,
    client: PlacesSearchClient,
    boundary: Boundary,
    latitude: float,
    longitude: float,
    category: AppCategory | None,
    radius_m: int,
    limit: int,
) -> tuple[NearbyPlace, ...]:
    """Return normalized places within the radius, nearest first.

    The provider polygon filter keeps the candidate set inside Tagaytay, and proximity bias puts
    the nearest in-city places first. Those are optimizations only: origin scope, place scope,
    radius, category membership, distance, ordering, and the final limit are all enforced here.
    """
    ensure_in_scope(boundary, latitude=latitude, longitude=longitude)

    # The polygon already confines candidates to the city, so a place inside a smaller local radius
    # is among the nearest in-city results. Keeping the provider limit equal to the app limit avoids
    # paying for extra Places results while preserving the nearest-up-to-limit set.
    candidates = await client.search_places(
        categories=provider_keys(category),
        polygons=boundary.polygons,
        name=None,
        limit=limit,
        bias=(longitude, latitude),
    )

    places: list[NearbyPlace] = []
    invalid_coordinates = 0
    out_of_scope = 0
    category_mismatch = 0
    outside_radius = 0

    for candidate in candidates:
        if not is_valid_coordinate(
            latitude=candidate.latitude, longitude=candidate.longitude
        ):
            invalid_coordinates += 1
            continue
        if not is_in_scope(
            boundary,
            latitude=candidate.latitude,
            longitude=candidate.longitude,
        ):
            out_of_scope += 1
            continue

        if category is not None:
            if not matches_app_category(candidate.categories, category):
                category_mismatch += 1
                continue
            resolved_category = category
        else:
            resolved_category = app_category_for(candidate.categories)
            if resolved_category is None:
                category_mismatch += 1
                continue

        distance = haversine_distance_meters(
            latitude1=latitude,
            longitude1=longitude,
            latitude2=candidate.latitude,
            longitude2=candidate.longitude,
        )
        if distance > radius_m + NEARBY_RADIUS_TOLERANCE_METERS:
            outside_radius += 1
            continue

        places.append(
            NearbyPlace(
                provider_place_id=candidate.provider_place_id,
                name=candidate.name or candidate.address or "Unnamed place",
                app_category=resolved_category,
                address=candidate.address,
                latitude=candidate.latitude,
                longitude=candidate.longitude,
                distance_meters=distance,
            )
        )

    dropped = invalid_coordinates + out_of_scope + category_mismatch + outside_radius
    if dropped:
        logger.warning(
            "Dropped %d nearby candidate(s): invalid_coordinates=%d out_of_scope=%d "
            "category_mismatch=%d outside_radius=%d",
            dropped,
            invalid_coordinates,
            out_of_scope,
            category_mismatch,
            outside_radius,
        )

    # Provider proximity is a ranking hint, not our contract. Recompute and tie-break by id so the
    # response is deterministic when two places are effectively equidistant.
    places.sort(key=lambda place: (place.distance_meters, place.provider_place_id))
    return tuple(places[:limit])
