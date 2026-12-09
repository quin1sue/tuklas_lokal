"""Application entry point for the Tuklas Lokal FastAPI backend.

Run locally with::

    uv run uvicorn api.main:app --reload

or ``uv run fastapi dev src/api/main.py``. Read ``api/AGENTS.md`` before extending this module.
"""

import logging
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager

from fastapi import FastAPI

from api import SERVICE_NAME, __version__
from api.content.loader import load_boundary
from api.core.config import get_settings
from api.core.errors import register_exception_handlers
from api.core.logging import configure_logging
from api.integrations.gemini import GeminiClueClient
from api.integrations.geoapify import (
    GeoapifyPlacesClient,
    create_places_http_client,
)
from api.integrations.geoapify_routing import GeoapifyRoutingClient
from api.integrations.wikimedia import WikimediaCommonsClient
from api.routers import discover, health, identify, places, routing, scope
from api.services.wikimedia_images import WikimediaImageResolver

logger = logging.getLogger(__name__)


@asynccontextmanager
async def lifespan(app: FastAPI) -> AsyncIterator[None]:
    """Run startup work, hand control to the app, then run shutdown work.

    The boundary is loaded here so a missing or malformed artifact stops the process at startup
    instead of turning every place into an ``out_of_scope`` answer later. The place-search slice
    also needs a Geoapify key, so a missing key fails here rather than at the first user search.
    One shared ``httpx.AsyncClient`` is created for the process and closed on shutdown; Place
    Details reuses it and, when configured, a separate details credential.
    """
    settings = get_settings()
    logger.info(
        "Starting %s version=%s env=%s", SERVICE_NAME, __version__, settings.app_env
    )

    places_key = settings.geoapify_places_api_key
    if places_key is None or not places_key.get_secret_value().strip():
        raise RuntimeError(
            "GEOAPIFY_PLACES_API_KEY is required for place search. "
            "Set it in api/.env (see api/.env.example)."
        )

    boundary = load_boundary()
    logger.info("Supported area: %s", boundary.name)

    details_key = settings.geoapify_place_details_api_key
    details_key_value = (
        details_key.get_secret_value().strip() if details_key is not None else ""
    )

    http_client = create_places_http_client()
    app.state.places_client = GeoapifyPlacesClient(
        http_client,
        places_key.get_secret_value(),
        place_details_api_key=details_key_value or None,
    )
    # Geoapify project keys work across its APIs. Routing therefore reuses the required Places
    # credential instead of introducing another secret; the key stays backend-only.
    app.state.routing_client = GeoapifyRoutingClient(
        http_client, places_key.get_secret_value()
    )
    # Wikimedia Commons is a credential-free, conservative image fallback. It shares the process
    # HTTP client and is resolved only after Geoapify supplies no safe image.
    app.state.wikimedia_client = WikimediaCommonsClient(
        settings.wikimedia_commons_api, http_client
    )
    app.state.wikimedia_image_resolver = WikimediaImageResolver(
        app.state.wikimedia_client
    )

    ai_key = settings.ai_api_key
    ai_key_value = ai_key.get_secret_value().strip() if ai_key is not None else ""
    clue_client: GeminiClueClient | None = None
    if ai_key_value:
        clue_client = GeminiClueClient(
            api_key=ai_key_value,
            model=settings.ai_model,
            timeout_seconds=settings.ai_timeout_seconds,
        )
    else:
        logger.warning(
            "AI_API_KEY is not set; /api/v1/identify will return ai_error until configured"
        )
    app.state.clue_client = clue_client

    try:
        yield
    finally:
        if clue_client is not None:
            await clue_client.aclose()
        await http_client.aclose()
        logger.info("Stopping %s", SERVICE_NAME)


def create_app() -> FastAPI:
    """Build the ASGI application. Exposed separately so tests can construct a fresh instance."""
    settings = get_settings()
    configure_logging(settings.log_level)

    app = FastAPI(
        title="Tuklas Lokal API",
        description=(
            "Backend for Tuklas Lokal, a Tagaytay City discovery app. "
            "Provider data is normalized into app-owned schemas."
        ),
        version=__version__,
        lifespan=lifespan,
    )
    register_exception_handlers(app)
    app.include_router(health.router)
    app.include_router(scope.router)
    app.include_router(places.router)
    app.include_router(routing.router)
    app.include_router(discover.router)
    app.include_router(identify.router)
    return app


app = create_app()
