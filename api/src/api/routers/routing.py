"""Walking and driving route endpoint.

``POST /api/v1/routes`` accepts an origin, a Tagaytay destination, and one app travel profile. A
POST is used so the precise origin is carried in the request body rather than a URL. The router
validates HTTP input and wires dependencies; scope, provider mode mapping, and normalization live in
``services/routing.py``.
"""

from typing import Annotated

from fastapi import APIRouter, Depends, Request

from api.content.loader import Boundary, load_boundary
from api.integrations.geoapify_routing import GeoapifyRoutingClient
from api.schemas.errors import ErrorEnvelope
from api.schemas.routing import RouteRequest, RouteResponse
from api.services.routing import plan_route

router = APIRouter(prefix="/api/v1", tags=["routing"])

BoundaryDependency = Annotated[Boundary, Depends(load_boundary)]


def get_routing_client(request: Request) -> GeoapifyRoutingClient:
    """Return the shared routing client created at startup; tests override this dependency."""
    return request.app.state.routing_client


RoutingClientDependency = Annotated[
    GeoapifyRoutingClient, Depends(get_routing_client)
]


@router.post(
    "/routes",
    response_model=RouteResponse,
    summary="Calculate a walking or driving route to a Tagaytay place",
    description=(
        "Accepts one WGS84 origin, one WGS84 destination, and a `walking` or `driving` profile. "
        "The destination must be inside Tagaytay; the origin may be outside because a user can "
        "travel into the city. Geoapify calculates the route, and the backend returns only "
        "normalized distance, duration, LineString geometry, and attribution. The origin is not "
        "logged or persisted."
    ),
    responses={
        404: {
            "model": ErrorEnvelope,
            "description": "No route exists for this profile (no_results).",
        },
        422: {
            "model": ErrorEnvelope,
            "description": "Invalid input (invalid_request), or a destination outside Tagaytay "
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
async def create_route_endpoint(
    payload: RouteRequest,
    boundary: BoundaryDependency,
    client: RoutingClientDependency,
) -> RouteResponse:
    return await plan_route(client=client, boundary=boundary, request=payload)
