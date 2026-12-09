"""Place search and detail endpoints.

``GET /api/v1/places/search`` searches Geoapify by name and/or app category inside the Tagaytay
boundary. ``GET /api/v1/places/{provider_place_id}`` fetches one place by the opaque id returned by
search. The router only validates HTTP input and wires dependencies; scope decisions and
normalization live in ``services/``.
"""

from typing import Annotated

from fastapi import APIRouter, Depends, Path, Query, Request

from api.content.loader import Boundary, load_boundary
from api.core.errors import AppError
from api.integrations.geoapify import GeoapifyPlacesClient
from api.schemas.errors import ErrorEnvelope
from api.schemas.place import AppCategory, PlaceDetailResponse, PlaceSearchResponse
from api.services.place_details import get_place_detail
from api.services.places import PLACE_ATTRIBUTION, search_places
from api.services.scope import SUPPORTED_AREA_NAME
from api.services.wikimedia_images import WikimediaImageResolver

router = APIRouter(prefix="/api/v1/places", tags=["places"])

BoundaryDependency = Annotated[Boundary, Depends(load_boundary)]


def get_places_client(request: Request) -> GeoapifyPlacesClient:
    """Return the shared client created at startup; tests override this dependency."""
    return request.app.state.places_client


PlacesClientDependency = Annotated[
    GeoapifyPlacesClient, Depends(get_places_client)
]


def get_wikimedia_image_resolver(request: Request) -> WikimediaImageResolver:
    """Return the shared Commons fallback created at startup."""
    return request.app.state.wikimedia_image_resolver


WikimediaImageResolverDependency = Annotated[
    WikimediaImageResolver, Depends(get_wikimedia_image_resolver)
]


@router.get(
    "/search",
    response_model=PlaceSearchResponse,
    summary=f"Search places by name or category inside {SUPPORTED_AREA_NAME}",
    description=(
        "Returns normalized places inside Tagaytay City. Provide `name`, `category`, or both. "
        "Optional `latitude`/`longitude` must both be present, must be inside Tagaytay, and are "
        "used only for distance ranking. Every provider result is re-checked against the city "
        "boundary before it is returned."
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
async def search_places_endpoint(
    boundary: BoundaryDependency,
    client: PlacesClientDependency,
    name: Annotated[
        str | None,
        Query(
            min_length=1,
            max_length=100,
            description="Place-name text, e.g. `Picnic Grove`.",
        ),
    ] = None,
    category: Annotated[
        AppCategory | None,
        Query(description="App-owned category. Not every provider place has one."),
    ] = None,
    latitude: Annotated[
        float | None,
        Query(
            ge=-90,
            le=90,
            description="Optional WGS84 latitude for distance ranking; requires longitude.",
        ),
    ] = None,
    longitude: Annotated[
        float | None,
        Query(
            ge=-180,
            le=180,
            description="Optional WGS84 longitude for distance ranking; requires latitude.",
        ),
    ] = None,
    limit: Annotated[
        int,
        Query(ge=1, le=50, description="Maximum results to return (1–50)."),
    ] = 20,
) -> PlaceSearchResponse:
    clean_name = name.strip() if name is not None else None
    if clean_name == "":
        clean_name = None

    issues: list[dict[str, str]] = []
    if clean_name is None and category is None:
        issues.append(
            {
                "field": "query",
                "message": "Provide a name, a category, or both.",
                "type": "missing_search_term",
            }
        )
    if (latitude is None) != (longitude is None):
        issues.append(
            {
                "field": "query.latitude" if latitude is None else "query.longitude",
                "message": "latitude and longitude must be provided together.",
                "type": "missing_pair",
            }
        )
    if issues:
        raise AppError(
            code="invalid_request",
            message="The request contains invalid fields.",
            status_code=422,
            details=issues,
        )

    places = await search_places(
        client=client,
        boundary=boundary,
        name=clean_name,
        category=category,
        latitude=latitude,
        longitude=longitude,
        limit=limit,
    )
    return PlaceSearchResponse(
        places=list(places),
        count=len(places),
        area=boundary.name,
        attribution=list(PLACE_ATTRIBUTION),
    )


# Keep the literal "/search" route above this dynamic route: FastAPI matches in declaration order,
# so "/search" must not be interpreted as a provider place id.
@router.get(
    "/{provider_place_id}",
    response_model=PlaceDetailResponse,
    summary=f"Get one place inside {SUPPORTED_AREA_NAME}",
    description=(
        "Fetches normalized details for the `provider_place_id` returned by the search "
        "endpoint. The id is opaque and must be URL-safe (letters, digits, `.`, `_`, `~`, `-`). "
        "The place's provider coordinates are checked against the Tagaytay boundary before it "
        "is returned."
    ),
    responses={
        404: {
            "model": ErrorEnvelope,
            "description": "The provider has no such place or it is unavailable (no_results).",
        },
        422: {
            "model": ErrorEnvelope,
            "description": "Invalid identifier (invalid_request), or a place outside Tagaytay "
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
async def place_details_endpoint(
    provider_place_id: Annotated[
        str,
        Path(
            min_length=3,
            max_length=2048,
            pattern=r"^[A-Za-z0-9._~-]+$",
            description=(
                "Opaque Geoapify `place_id` from a search result. Restricted to URL-safe "
                "characters so it can be used safely as a path segment."
            ),
        ),
    ],
    boundary: BoundaryDependency,
    client: PlacesClientDependency,
    image_fallback: WikimediaImageResolverDependency,
) -> PlaceDetailResponse:
    place = await get_place_detail(
        client=client,
        boundary=boundary,
        provider_place_id=provider_place_id,
        image_fallback=image_fallback,
    )
    return PlaceDetailResponse(
        place=place,
        area=boundary.name,
        attribution=list(PLACE_ATTRIBUTION),
    )
