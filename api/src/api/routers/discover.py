"""Nearby discovery endpoint.

``GET /api/v1/discover/nearby`` returns places around an in-scope origin, nearest first. The
router only validates HTTP input and wires dependencies; origin/place scope, radius, category
membership, distance, ordering, and the final limit live in ``services/places.py``.
"""

from typing import Annotated

from fastapi import APIRouter, Depends, Query

from api.content.loader import Boundary, load_boundary
from api.integrations.geoapify import GeoapifyPlacesClient
from api.routers.places import get_places_client
from api.schemas.errors import ErrorEnvelope
from api.schemas.place import AppCategory, NearbyResponse
from api.services.places import PLACE_ATTRIBUTION, discover_nearby
from api.services.scope import SUPPORTED_AREA_NAME

router = APIRouter(prefix="/api/v1/discover", tags=["discover"])

BoundaryDependency = Annotated[Boundary, Depends(load_boundary)]
PlacesClientDependency = Annotated[
    GeoapifyPlacesClient, Depends(get_places_client)
]


@router.get(
    "/nearby",
    response_model=NearbyResponse,
    summary=f"Discover places near an origin inside {SUPPORTED_AREA_NAME}",
    description=(
        "Returns normalized places inside Tagaytay City and the requested straight-line radius, "
        "ordered nearest first. The radius is a search aid, not the city boundary: every place is "
        "also checked against Tagaytay. `category` is optional; without it, all supported app "
        "categories are queried. Distances are computed by the backend in meters."
    ),
    responses={
        422: {
            "model": ErrorEnvelope,
            "description": "Invalid input (invalid_request), or an origin outside Tagaytay "
            "(out_of_scope).",
        },
        429: {
            "model": ErrorEnvelope,
            "description": "Geoapify quota or rate limit reached (quota_exceeded).",
        },
        502: {
            "model": ErrorEnvelope,
            "description": "Provider failure or malformed provider payload (provider_error).",
        },
        504: {
            "model": ErrorEnvelope,
            "description": "Provider timeout (provider_timeout).",
        },
    },
)
async def nearby_endpoint(
    boundary: BoundaryDependency,
    client: PlacesClientDependency,
    latitude: Annotated[
        float,
        Query(
            ge=-90,
            le=90,
            description="WGS84 latitude of the discovery origin.",
        ),
    ],
    longitude: Annotated[
        float,
        Query(
            ge=-180,
            le=180,
            description="WGS84 longitude of the discovery origin.",
        ),
    ],
    category: Annotated[
        AppCategory | None,
        Query(
            description="Optional app-owned category. Without it, all supported categories are "
            "queried."
        ),
    ] = None,
    radius_m: Annotated[
        int,
        Query(
            ge=100,
            le=10_000,
            description="Straight-line search radius in meters (100–10,000).",
        ),
    ] = 1_000,
    limit: Annotated[
        int,
        Query(ge=1, le=50, description="Maximum results to return (1–50)."),
    ] = 20,
) -> NearbyResponse:
    places = await discover_nearby(
        client=client,
        boundary=boundary,
        latitude=latitude,
        longitude=longitude,
        category=category,
        radius_m=radius_m,
        limit=limit,
    )
    return NearbyResponse(
        places=list(places),
        count=len(places),
        area=boundary.name,
        attribution=list(PLACE_ATTRIBUTION),
    )
