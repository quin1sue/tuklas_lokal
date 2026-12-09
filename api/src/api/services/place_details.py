"""Place Details orchestration.

The service fetches one provider place by the opaque ``provider_place_id`` from search, verifies
that its coordinates are inside the Tagaytay boundary with the same local check used by search, and
then normalizes it into the app-owned ``PlaceDetail`` contract.

A provider identifier is not proof of location: the id may have been stored, hand-edited, or come
from another provider API. The provider has no filter on this endpoint, so the local point-in-polygon
test is the only thing enforcing the product boundary.
"""

import logging
from typing import Protocol
from urllib.parse import urlsplit

from api.content.loader import Boundary
from api.core.errors import AppError
from api.integrations.geoapify import ProviderPlaceDetail, ProviderPlaceImage
from api.schemas.place import PlaceDetail, PlaceImage
from api.services.categories import app_category_for
from api.services.scope import ensure_in_scope

logger = logging.getLogger(__name__)

PLACE_NOT_FOUND_MESSAGE = "That place is not available."
MAX_IMAGE_URL_LENGTH = 2048
MAX_IMAGE_ATTRIBUTION_LENGTH = 1000


def _https_url(value: str | None) -> str | None:
    """Return a safe absolute HTTPS URL or ``None``.

    Image and source URLs come from user-editable OpenStreetMap tags. Reject credentials, non-HTTPS
    schemes, whitespace, and URLs that are too long rather than exposing them to Flutter. A rejected
    image simply means the optional image is absent.
    """
    if value is None:
        return None
    value = value.strip()
    if not value or len(value) > MAX_IMAGE_URL_LENGTH:
        return None
    if any(character.isspace() for character in value):
        return None
    try:
        parsed = urlsplit(value)
        parsed.port  # force validation of a malformed port
    except ValueError:
        return None
    if parsed.scheme.lower() != "https":
        return None
    if not parsed.hostname or parsed.username is not None or parsed.password is not None:
        return None
    return value


def _image_attribution(image: ProviderPlaceImage) -> str | None:
    """Keep provider attribution without mislabelling the OSM data license as a photo license."""
    parts: list[str] = []
    if image.source_reference:
        parts.append(f"Wikimedia Commons: {image.source_reference.strip()}")
    if image.attribution:
        parts.append(image.attribution.strip())
    if not parts:
        return None
    combined = " · ".join(parts)
    return combined[:MAX_IMAGE_ATTRIBUTION_LENGTH]


def _normalize_image(image: ProviderPlaceImage | None) -> PlaceImage | None:
    if image is None:
        return None
    image_url = _https_url(image.url)
    if image_url is None:
        return None
    return PlaceImage(
        url=image_url,
        provider="geoapify",
        attribution=_image_attribution(image),
        source_url=_https_url(image.source_url),
    )


class PlaceDetailsClient(Protocol):
    """The provider capability this service needs, so tests can inject a fake."""

    async def get_place_details(
        self, *, provider_place_id: str
    ) -> ProviderPlaceDetail | None: ...


class PlaceImageFallback(Protocol):
    """Optional secondary image provider, kept outside the primary Details failure path."""

    async def resolve(
        self,
        *,
        provider_place_id: str,
        place_name: str | None,
        latitude: float,
        longitude: float,
    ) -> PlaceImage | None: ...


async def get_place_detail(
    *,
    client: PlaceDetailsClient,
    boundary: Boundary,
    provider_place_id: str,
    image_fallback: PlaceImageFallback | None = None,
) -> PlaceDetail:
    """Return one normalized place, or raise an app error.

    ``None`` from the client means the provider has no such place (``no_results`` / 404). An
    out-of-scope place raises ``out_of_scope`` exactly like search, so the client sees one consistent
    scope contract.
    """
    detail = await client.get_place_details(provider_place_id=provider_place_id)
    if detail is None:
        raise AppError(
            code="no_results",
            message=PLACE_NOT_FOUND_MESSAGE,
            status_code=404,
        )

    ensure_in_scope(
        boundary, latitude=detail.latitude, longitude=detail.longitude
    )

    image = _normalize_image(detail.image)
    if image is None and image_fallback is not None:
        try:
            image = await image_fallback.resolve(
                provider_place_id=detail.provider_place_id,
                place_name=detail.name,
                latitude=detail.latitude,
                longitude=detail.longitude,
            )
        except Exception as exc:  # The fallback must never fail a valid Details response.
            logger.warning(
                "Wikimedia image fallback failed type=%s", type(exc).__name__
            )
            image = None

    return PlaceDetail(
        provider_place_id=detail.provider_place_id,
        name=detail.name or detail.address or "Unnamed place",
        app_category=app_category_for(detail.categories),
        address=detail.address,
        latitude=detail.latitude,
        longitude=detail.longitude,
        website=detail.website,
        opening_hours=detail.opening_hours,
        description=detail.description,
        image=image,
    )
