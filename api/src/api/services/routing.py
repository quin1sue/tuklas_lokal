"""Walking and driving route orchestration.

The destination is checked against the Tagaytay boundary before any provider call. The origin is
deliberately **not** scope-checked: a user may start just outside Tagaytay and travel into it. The
service maps app profile names to Geoapify mode names and normalizes the provider route into the
app contract. It does not persist the origin, destination, or route.
"""

import logging
from typing import Protocol

from api.content.loader import Boundary
from api.core.errors import AppError
from api.integrations.geoapify_routing import (
    NO_ROUTE_MESSAGE,
    ProviderRoute,
    ProviderTravelMode,
)
from api.schemas.routing import (
    RouteGeometry,
    RouteRequest,
    RouteResponse,
    TravelProfile,
)
from api.services.places import PLACE_ATTRIBUTION
from api.services.scope import ensure_in_scope

logger = logging.getLogger(__name__)

PROVIDER_TRAVEL_MODES: dict[TravelProfile, ProviderTravelMode] = {
    TravelProfile.WALKING: "walk",
    TravelProfile.DRIVING: "drive",
}


class RouteClient(Protocol):
    """The provider capability this service needs, so tests can inject a fake."""

    async def get_route(
        self,
        *,
        origin_latitude: float,
        origin_longitude: float,
        destination_latitude: float,
        destination_longitude: float,
        mode: ProviderTravelMode,
    ) -> ProviderRoute | None: ...


async def plan_route(
    *, client: RouteClient, boundary: Boundary, request: RouteRequest
) -> RouteResponse:
    """Return one normalized route, raising an app error when no route can be produced."""
    ensure_in_scope(
        boundary,
        latitude=request.destination.latitude,
        longitude=request.destination.longitude,
    )

    provider_route = await client.get_route(
        origin_latitude=request.origin.latitude,
        origin_longitude=request.origin.longitude,
        destination_latitude=request.destination.latitude,
        destination_longitude=request.destination.longitude,
        mode=PROVIDER_TRAVEL_MODES[request.profile],
    )
    if provider_route is None:
        raise AppError(
            code="no_results",
            message=NO_ROUTE_MESSAGE,
            status_code=404,
        )

    return RouteResponse(
        profile=request.profile,
        distance_meters=provider_route.distance_meters,
        duration_seconds=provider_route.duration_seconds,
        geometry=RouteGeometry(coordinates=list(provider_route.coordinates)),
        attribution=list(PLACE_ATTRIBUTION),
    )
