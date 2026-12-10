"""AI place-identification endpoint.

``POST /api/v1/identify`` accepts one multipart image, validates and decodes it, asks Gemini for
structured clues, then searches Geoapify through the existing place-search service. The provider
client and AI client are injected so tests can replace both without network access.
"""

import asyncio
import logging
from typing import Annotated

from fastapi import APIRouter, Depends, File, Request, UploadFile

from api.content.loader import Boundary, load_boundary
from api.core.config import Settings, get_settings
from api.core.errors import AppError
from api.integrations.gemini import AI_ERROR_MESSAGE, ClueExtractionClient
from api.integrations.geoapify import (
    PROVIDER_TIMEOUT_MESSAGE,
    GeoapifyPlacesClient,
)
from api.routers.places import get_places_client
from api.schemas.errors import ErrorEnvelope
from api.schemas.identify import IdentifyResponse
from api.services.identify import identify_places
from api.services.image_validation import validate_upload
from api.services.scope import SUPPORTED_AREA_NAME

logger = logging.getLogger(__name__)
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


async def _abort_if_disconnected(request: Request) -> None:
    if await request.is_disconnected():
        logger.info("Identify request aborted after client disconnect")
        raise AppError(
            code="invalid_request",
            message="Request cancelled because the client disconnected.",
            status_code=499,
        )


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
    request: Request,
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
    await _abort_if_disconnected(request)

    loop = asyncio.get_running_loop()
    deadline = loop.time() + settings.identify_timeout_seconds

    ai_remaining = max(0.0, deadline - loop.time())
    try:
        async with asyncio.timeout(ai_remaining):
            clues = await clue_client.extract_clues(
                image_bytes=validated.data,
                mime_type=validated.content_type,
            )
    except TimeoutError as exc:
        logger.warning(
            "Identify AI phase exceeded overall deadline timeout=%.2fs",
            settings.identify_timeout_seconds,
        )
        raise AppError(
            code="ai_error",
            message=AI_ERROR_MESSAGE,
            status_code=502,
        ) from exc

    await _abort_if_disconnected(request)

    places_remaining = deadline - loop.time()
    if places_remaining <= 0:
        logger.warning(
            "Identify place lookup skipped after deadline exhausted timeout=%.2fs",
            settings.identify_timeout_seconds,
        )
        raise AppError(
            code="provider_timeout",
            message=PROVIDER_TIMEOUT_MESSAGE,
            status_code=504,
        )

    try:
        async with asyncio.timeout(places_remaining):
            return await identify_places(
                clues=clues,
                client=places_client,
                boundary=boundary,
            )
    except TimeoutError as exc:
        logger.warning(
            "Identify place lookup timed out remaining=%.2fs timeout=%.2fs",
            places_remaining,
            settings.identify_timeout_seconds,
        )
        raise AppError(
            code="provider_timeout",
            message=PROVIDER_TIMEOUT_MESSAGE,
            status_code=504,
        ) from exc
