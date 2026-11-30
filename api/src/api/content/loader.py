"""Load the checked-in Tagaytay City boundary.

Route handlers never read files: they depend on :func:`load_boundary`, which parses and validates the
artifact once per process. A missing or malformed artifact raises :class:`BoundaryDataError`, which
is deliberately not an ``AppError``: it is a deployment/configuration fault, so the application
refuses to start rather than silently treating every place as out of scope.
"""

import json
import logging
from dataclasses import dataclass
from functools import lru_cache
from pathlib import Path

from api.schemas.boundary import (
    BoundaryCollection,
    MultiPolygonGeometry,
    PolygonGeometry,
)

logger = logging.getLogger(__name__)

BOUNDARY_PATH = Path(__file__).parent / "geo" / "tagaytay_city_boundary.geojson"

Ring = tuple[tuple[float, float], ...]
Polygon = tuple[Ring, ...]  # exterior ring first, then holes


class BoundaryDataError(RuntimeError):
    """The boundary artifact is missing, malformed, or fails its integrity checks."""


@dataclass(frozen=True, slots=True)
class Boundary:
    """An app-owned, validated boundary: GeoJSON positions converted to plain tuples."""

    name: str
    official_name: str
    source: str
    licence: str
    attribution: str
    osm_id: int
    osm_version: int | None
    retrieved: str
    polygons: tuple[Polygon, ...]

    @property
    def point_count(self) -> int:
        return sum(len(ring) for polygon in self.polygons for ring in polygon)


def _to_ring(positions: list[list[float]], *, name: str) -> Ring:
    ring = tuple((float(position[0]), float(position[1])) for position in positions)
    if len(ring) < 4:
        raise BoundaryDataError(f"{name}: a ring needs at least 4 positions")
    if ring[0] != ring[-1]:
        raise BoundaryDataError(f"{name}: a ring must be closed (first == last position)")
    for longitude, latitude in ring:
        if not -180.0 <= longitude <= 180.0 or not -90.0 <= latitude <= 90.0:
            raise BoundaryDataError(f"{name}: ring position outside valid lon/lat ranges")
    return ring


def _to_polygons(geometry: PolygonGeometry | MultiPolygonGeometry) -> tuple[Polygon, ...]:
    if isinstance(geometry, PolygonGeometry):
        return (tuple(_to_ring(ring, name="polygon") for ring in geometry.coordinates),)
    return tuple(
        tuple(_to_ring(ring, name="multipolygon") for ring in polygon)
        for polygon in geometry.coordinates
    )


@lru_cache
def load_boundary() -> Boundary:
    """Parse, validate, and cache the boundary artifact."""
    try:
        raw = json.loads(BOUNDARY_PATH.read_text(encoding="utf-8"))
    except FileNotFoundError as exc:
        raise BoundaryDataError(
            f"Boundary artifact missing: {BOUNDARY_PATH.name}"
        ) from exc
    except json.JSONDecodeError as exc:
        raise BoundaryDataError(
            f"Boundary artifact is not valid JSON: {BOUNDARY_PATH.name}"
        ) from exc

    collection = BoundaryCollection.model_validate(raw)
    if len(collection.features) != 1:
        raise BoundaryDataError(
            "Boundary artifact must contain exactly one feature (Tagaytay City)"
        )

    feature = collection.features[0]
    properties = feature.properties
    boundary = Boundary(
        name=properties.name,
        official_name=properties.official_name or properties.name,
        source=properties.source,
        licence=properties.licence,
        attribution=properties.attribution,
        osm_id=properties.osm_id,
        osm_version=properties.osm_version,
        retrieved=properties.retrieved,
        polygons=_to_polygons(feature.geometry),
    )

    logger.info(
        "Loaded boundary %s (source=%s osm_id=%s polygons=%d points=%d)",
        boundary.name,
        boundary.source,
        boundary.osm_id,
        len(boundary.polygons),
        boundary.point_count,
    )
    return boundary
