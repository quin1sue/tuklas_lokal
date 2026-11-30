"""Plain-Python geometry helpers.

One point-in-polygon predicate does not justify a geometry library, so this uses the standard
library only. GeoJSON positions are ``[longitude, latitude]``; every caller below takes the two as
separate named arguments to make swapping them impossible by accident.
"""

from collections.abc import Sequence
from math import asin, cos, isfinite, radians, sin, sqrt

EARTH_RADIUS_METERS = 6_371_008.8  # IUGG mean Earth radius

Point = Sequence[float]
Ring = Sequence[Point]
Polygon = Sequence[Ring]  # exterior ring first, then holes
Polygons = Sequence[Polygon]


def is_valid_coordinate(*, latitude: float, longitude: float) -> bool:
    """Return whether a WGS84 coordinate is finite and within the valid ranges."""
    return (
        isfinite(latitude)
        and isfinite(longitude)
        and -90.0 <= latitude <= 90.0
        and -180.0 <= longitude <= 180.0
    )


def haversine_distance_meters(
    *,
    latitude1: float,
    longitude1: float,
    latitude2: float,
    longitude2: float,
) -> float:
    """Great-circle distance between two WGS84 points, in meters.

    Haversine is stable for the short, city-scale distances this app deals with and needs only the
    standard library. It measures straight-line separation on a spherical Earth, not travel
    distance along roads.
    """
    lat1 = radians(latitude1)
    lat2 = radians(latitude2)
    delta_latitude = lat2 - lat1
    delta_longitude = radians(longitude2 - longitude1)

    a = (
        sin(delta_latitude / 2.0) ** 2
        + cos(lat1) * cos(lat2) * sin(delta_longitude / 2.0) ** 2
    )
    # Clamp for the tiny floating-point overshoot that can make sqrt(a) undefined at antipodes.
    return 2.0 * EARTH_RADIUS_METERS * asin(sqrt(min(1.0, a)))


def point_in_ring(longitude: float, latitude: float, ring: Ring) -> bool:
    """Even-odd ray casting: count ring segments crossed by a ray heading east from the point.

    Closed rings (first position repeated at the end) are expected; the repeated closing position is
    harmless because it contributes a zero-length segment. A point exactly on an edge is not
    guaranteed to be classified either way — acceptable for scope checks, where a place that close
    to the boundary is ambiguous anyway.
    """
    if len(ring) < 3:
        return False

    inside = False
    previous = ring[-1]
    for current in ring:
        x1, y1 = previous[0], previous[1]
        x2, y2 = current[0], current[1]
        if (y1 > latitude) != (y2 > latitude):
            crossing_longitude = (x2 - x1) * (latitude - y1) / (y2 - y1) + x1
            if longitude < crossing_longitude:
                inside = not inside
        previous = current
    return inside


def point_in_polygon(longitude: float, latitude: float, rings: Ring) -> bool:
    """Inside the exterior ring and outside every hole. ``rings`` is GeoJSON ring order."""
    if not rings:
        return False
    exterior, *holes = rings
    if not point_in_ring(longitude, latitude, exterior):
        return False
    return not any(point_in_ring(longitude, latitude, hole) for hole in holes)


def point_in_multipolygon(
    longitude: float, latitude: float, polygons: Polygons
) -> bool:
    """Inside any one of the polygons."""
    return any(
        point_in_polygon(longitude, latitude, polygon) for polygon in polygons
    )
