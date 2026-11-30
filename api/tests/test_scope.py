"""Boundary artifact and Tagaytay scope-service tests.

The landmark coordinates were geocoded through Nominatim on 2026-11-29 (source objects are recorded
beside each point) and matched this polygon at retrieval time; see
``src/api/content/geo/tagaytay_city_boundary.SOURCE.md``. They double as a regression check: if the
artifact is replaced by a wrong or mangled polygon, these fail.
"""

import pytest

from api.content.loader import BOUNDARY_PATH, load_boundary
from api.core.errors import AppError
from api.services.scope import ensure_in_scope, is_in_scope

INSIDE_POINTS = [
    ("People's Park in the Sky", 14.1420861, 121.0218262, "OSM way 34688952"),
    ("Olivarez Plaza", 14.1175347, 120.9619564, "OSM relation 19073230"),
    ("Picnic Grove", 14.1247707, 120.9986630, "OSM way 34658002"),
]

OUTSIDE_POINTS = [
    ("Alfonso town centre (Cavite)", 14.1380464, 120.8554205, "OSM relation 1491415"),
    ("Talisay town centre (Batangas)", 14.0936564, 121.0205863, "OSM relation 6939785"),
]


def test_boundary_artifact_is_present_and_sourced() -> None:
    boundary = load_boundary()

    assert BOUNDARY_PATH.exists()
    assert boundary.name == "Tagaytay City"
    assert boundary.source == "OpenStreetMap"
    assert boundary.licence == "ODbL-1.0"
    assert boundary.attribution == "© OpenStreetMap contributors"
    assert boundary.osm_id == 1491134
    assert boundary.retrieved == "2026-11-29"
    assert boundary.point_count > 100


def test_boundary_rings_are_closed_and_within_lon_lat_ranges() -> None:
    boundary = load_boundary()

    for polygon in boundary.polygons:
        assert polygon, "a polygon must have at least an exterior ring"
        for ring in polygon:
            assert ring[0] == ring[-1]
            assert all(-180 <= lon <= 180 and -90 <= lat <= 90 for lon, lat in ring)


@pytest.mark.parametrize(("name", "latitude", "longitude", "source"), INSIDE_POINTS)
def test_known_tagaytay_places_are_in_scope(
    name: str, latitude: float, longitude: float, source: str
) -> None:
    boundary = load_boundary()

    assert is_in_scope(boundary, latitude=latitude, longitude=longitude), (
        f"{name} ({source}) should be inside Tagaytay City"
    )


@pytest.mark.parametrize(("name", "latitude", "longitude", "source"), OUTSIDE_POINTS)
def test_neighbouring_towns_are_out_of_scope(
    name: str, latitude: float, longitude: float, source: str
) -> None:
    boundary = load_boundary()

    assert not is_in_scope(boundary, latitude=latitude, longitude=longitude), (
        f"{name} ({source}) should be outside Tagaytay City"
    )


def test_ensure_in_scope_passes_for_in_scope_coordinate() -> None:
    ensure_in_scope(load_boundary(), latitude=14.1175347, longitude=120.9619564)


def test_ensure_in_scope_raises_out_of_scope_error() -> None:
    with pytest.raises(AppError) as raised:
        ensure_in_scope(load_boundary(), latitude=14.1380464, longitude=120.8554205)

    error = raised.value
    assert error.code == "out_of_scope"
    assert error.status_code == 422
    assert error.details == {
        "latitude": 14.1380464,
        "longitude": 120.8554205,
        "supported_area": "Tagaytay City",
    }
