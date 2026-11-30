"""Liveness endpoint.

This reports only that the API process can accept and answer an HTTP request. It deliberately does
not call Geoapify, the vision AI provider, or any other external dependency.
"""

from fastapi import APIRouter

from api import SERVICE_NAME, __version__
from api.schemas.health import HealthResponse

router = APIRouter(tags=["system"])


@router.get(
    "/health",
    response_model=HealthResponse,
    summary="Liveness check",
    description=(
        "Confirms the API process is running and responding. Does not verify external providers "
        "(Geoapify, vision AI) or network connectivity."
    ),
)
async def health() -> HealthResponse:
    return HealthResponse(status="ok", service=SERVICE_NAME, version=__version__)
