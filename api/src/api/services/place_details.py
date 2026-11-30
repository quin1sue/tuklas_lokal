"""Place Details orchestration.

The service fetches one provider place by the opaque ``provider_place_id`` from search, verifies
that its coordinates are inside the Tagaytay boundary with the same local check used by search, and
then normalizes it into the app-owned ``PlaceDetail`` contract.

A provider identifier is not proof of location: the id may have been stored, hand-edited, or come
from another provider API. The provider has no filter on this endpoint, so the local point-in-polygon
test is the only thing enforcing the product boundary.
"""

from typing import Protocol

from api.content.loader import Boundary
from api.core.errors import AppError
from api.integrations.geoapify import ProviderPlaceDetail
from api.schemas.place import PlaceDetail
from api.services.categories import app_category_for
from api.services.scope import ensure_in_scope

PLACE_NOT_FOUND_MESSAGE = "That place is not available."


class PlaceDetailsClient(Protocol):
    """The provider capability this service needs, so tests can inject a fake."""

    async def get_place_details(
        self, *, provider_place_id: str
    ) -> ProviderPlaceDetail | None: ...


async def get_place_detail(
    *,
    client: PlaceDetailsClient,
    boundary: Boundary,
    provider_place_id: str,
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
    )
