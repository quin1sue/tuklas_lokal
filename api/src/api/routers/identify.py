"""AI place-identification endpoint.

``POST /api/v1/identify`` accepts one multipart image, validates and decodes it, asks Gemini for
structured clues, then searches Geoapify through the existing place-search service. The provider
client and AI client are injected so tests can replace both without network access.
"""

from typing import Annotated

from fastapi import APIRouter, Depends, File, Request, UploadFile

from api.content.loader import Boundary, load_boundary
from api.core.config import Settings, get_settings
from api.core.errors import AppError
from api.integrations.gemini import ClueExtractionClient
from api.integrations.geoapify import GeoapifyPlacesClient
from api.routers.places import get_places_client
from api.schemas.errors import ErrorEnvelope
from api.schemas.identify import IdentifyResponse
from api.services.identify import identify_places
from api.services.image_validation import validate_upload
from api.services.scope import SUPPORTED_AREA_NAME

router = APIRouter(prefix="/api/v1", tags=["identify"])

BoundaryDependency = Annotated[Boundary, Depends(load_boundary)]
PlacesClientDependency = Annotated[
    GeoapifyPlacesClient, Depends(get_places_client)
]
SettingsDependency = Annotated[Settings, Depends(get_settings)]


def get_clue_client(request: Request) -> ClueExtractionClient:
    """Return the AI client when configured, or a clear configuration error."""
    client = getattr(request.app.state, "clue_client", None)
    if client is None:
        raise AppError(
            code="ai_error",
            message=(
                "Photo identification is not configured. "
                "Set AI_API_KEY in the backend environment."
            ),
            status_code=502,
        )
    return client


ClueClientDependency = Annotated[
    ClueExtractionClient, Depends(get_clue_client)
]


@router.post(
    "/identify",
    response_model=IdentifyResponse,
    summary=f"Identify a place from a photo inside {SUPPORTED_AREA_NAME}",
    description=(
        "Accepts one JPEG, PNG, or WebP image. Gemini extracts only visible clues; candidate "
        "place facts come from Geoapify and every candidate is checked against Tagaytay City. "
        "Returns matched, possible_matches, insufficient_evidence, or no_matches. No confidence "
        "percentage is returned."
    ),
    responses={
        422: {
            "model": ErrorEnvelope,
            "description": "Invalid image (invalid_image) or malformed request "
            "(invalid_request).",
        },
        429: {
            "model": ErrorEnvelope,
            "description": "Geoapify quota or rate limit reached (quota_exceeded).",
        },
        502: {
            "model": ErrorEnvelope,
            "description": "Gemini failure (ai_error) or Geoapify failure (provider_error).",
        },
        504: {
            "model": ErrorEnvelope,
            "description": "Geoapify timeout (provider_timeout).",
        },
    },
)
async def identify_endpoint(
    boundary: BoundaryDependency,
    places_client: PlacesClientDependency,
    clue_client: ClueClientDependency,
    settings: SettingsDependency,
    image: Annotated[
        UploadFile,
        File(description="JPEG, PNG, or WebP image of the place to identify."),
    ],
) -> IdentifyResponse:
    validated = await validate_upload(
        image,
        max_bytes=settings.ai_max_image_bytes,
        max_pixels=settings.ai_max_image_pixels,
    )
    clues = await clue_client.extract_clues(
        image_bytes=validated.data,
        mime_type=validated.content_type,
    )
    return await identify_places(
        clues=clues,
        client=places_client,
        boundary=boundary,
    )
