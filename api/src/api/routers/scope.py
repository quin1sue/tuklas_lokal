"""Scope endpoints.

``GET /api/v1/scope/check`` lets the client tell the user up front that a coordinate is outside
Tagaytay, instead of waiting for a search to fail. Future place endpoints keep the same rule through
``services.scope.ensure_in_scope``.
"""

from typing import Annotated

from fastapi import APIRouter, Depends, Query

from api.content.loader import Boundary, load_boundary
from api.schemas.errors import ErrorEnvelope
from api.schemas.scope import ScopeCheckResponse
from api.services.scope import SUPPORTED_AREA_NAME, is_in_scope

router = APIRouter(prefix="/api/v1/scope", tags=["scope"])

BoundaryDependency = Annotated[Boundary, Depends(load_boundary)]


@router.get(
    "/check",
    response_model=ScopeCheckResponse,
    summary=f"Check whether a coordinate is inside {SUPPORTED_AREA_NAME}",
    description=(
        "Returns whether WGS84 coordinates are inside the supported area. This is the same check "
        "that discovery and search endpoints will apply; it makes no provider calls and spends no "
        "credits."
    ),
    responses={
        422: {
            "model": ErrorEnvelope,
            "description": "Invalid coordinates (invalid_request) or outside the area when the "
            "caller requires in-scope input.",
        }
    },
)
async def check_scope(
    latitude: Annotated[
        float,
        Query(
            ge=-90,
            le=90,
            description="WGS84 latitude in decimal degrees, e.g. 14.1175.",
        ),
    ],
    longitude: Annotated[
        float,
        Query(
            ge=-180,
            le=180,
            description="WGS84 longitude in decimal degrees, e.g. 120.9620.",
        ),
    ],
    boundary: BoundaryDependency,
) -> ScopeCheckResponse:
    return ScopeCheckResponse(
        in_scope=is_in_scope(boundary, latitude=latitude, longitude=longitude),
        area=boundary.name,
        attribution=boundary.attribution,
    )
