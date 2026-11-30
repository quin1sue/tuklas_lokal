"""Tagaytay City scope decisions.

This module is the single authority on whether a coordinate is supported by the product. Routers
call it; integrations must not (provider-side filtering is an optimization, never the contract).
"""

from api.content.loader import Boundary
from api.core.errors import AppError
from api.utils.geo import point_in_multipolygon

SUPPORTED_AREA_NAME = "Tagaytay City"
OUT_OF_SCOPE_MESSAGE = (
    "That location is outside the area Tuklas Lokal supports. "
    "Only places inside Tagaytay City are available."
)


def is_in_scope(boundary: Boundary, *, latitude: float, longitude: float) -> bool:
    """Return whether the coordinate lies inside the supported area."""
    return point_in_multipolygon(longitude, latitude, boundary.polygons)


def ensure_in_scope(boundary: Boundary, *, latitude: float, longitude: float) -> None:
    """Raise ``out_of_scope`` for coordinates outside the supported area.

    Search/discovery slices call this before spending provider credits and return the error envelope
    with a hint, rather than an unexplained empty result list.
    """
    if is_in_scope(boundary, latitude=latitude, longitude=longitude):
        return
    raise AppError(
        code="out_of_scope",
        message=OUT_OF_SCOPE_MESSAGE,
        status_code=422,
        details={
            "latitude": latitude,
            "longitude": longitude,
            "supported_area": boundary.name,
        },
    )
