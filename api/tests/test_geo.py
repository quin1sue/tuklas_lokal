"""Unit tests for the point-in-polygon helpers.

The coordinates here are a synthetic unit square, not real-world data — deliberately tiny so the
expected answers can be reasoned about by hand.
"""

from math import inf

import pytest

from api.utils.geo import (
    haversine_distance_meters,
    is_valid_coordinate,
    point_in_multipolygon,
    point_in_polygon,
    point_in_ring,
)

SQUARE = ((0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0), (0.0, 0.0))
HOLE = ((0.4, 0.4), (0.6, 0.4), (0.6, 0.6), (0.4, 0.6), (0.4, 0.4))


def test_point_in_ring_inside_and_outside() -> None:
    assert point_in_ring(0.5, 0.5, SQUARE) is True
    assert point_in_ring(1.5, 0.5, SQUARE) is False
    assert point_in_ring(0.5, 1.5, SQUARE) is False
    assert point_in_ring(-0.1, 0.1, SQUARE) is False


def test_point_in_ring_handles_concave_shapes() -> None:
    # An arrowhead notch: (0.5, 0.5) is a notch cut out of the right side.
    concave = (
        (0.0, 0.0),
        (1.0, 0.0),
        (0.5, 0.5),
        (1.0, 1.0),
        (0.0, 1.0),
        (0.0, 0.0),
    )
    assert point_in_ring(0.25, 0.5, concave) is True
    assert point_in_ring(0.75, 0.5, concave) is False


def test_point_in_polygon_excludes_holes() -> None:
    polygon = (SQUARE, HOLE)

    assert point_in_polygon(0.2, 0.2, polygon) is True
    assert point_in_polygon(0.5, 0.5, polygon) is False
    assert point_in_polygon(1.5, 0.5, polygon) is False


def test_point_in_polygon_without_rings_is_false() -> None:
    assert point_in_polygon(0.5, 0.5, ()) is False


def test_point_in_multipolygon_checks_every_polygon() -> None:
    far_square = tuple((x + 2.0, y) for x, y in SQUARE)
    polygons = ((SQUARE,), (far_square,))

    assert point_in_multipolygon(0.5, 0.5, polygons) is True
    assert point_in_multipolygon(2.5, 0.5, polygons) is True
    assert point_in_multipolygon(1.5, 0.5, polygons) is False


def test_haversine_zero_distance() -> None:
    assert (
        haversine_distance_meters(
            latitude1=14.1175,
            longitude1=120.9620,
            latitude2=14.1175,
            longitude2=120.9620,
        )
        == 0.0
    )


def test_haversine_one_degree_of_latitude_is_about_111_km() -> None:
    distance = haversine_distance_meters(
        latitude1=0.0,
        longitude1=0.0,
        latitude2=1.0,
        longitude2=0.0,
    )

    assert distance == pytest.approx(111_195.08, rel=1e-6)


def test_haversine_returns_meters_and_is_symmetric() -> None:
    one_way = haversine_distance_meters(
        latitude1=14.1175347,
        longitude1=120.9619564,
        latitude2=14.1265279,
        longitude2=120.9619564,
    )
    reverse = haversine_distance_meters(
        latitude1=14.1265279,
        longitude1=120.9619564,
        latitude2=14.1175347,
        longitude2=120.9619564,
    )

    assert one_way == pytest.approx(1_000.0, abs=0.01)
    assert reverse == pytest.approx(one_way, abs=1e-9)


@pytest.mark.parametrize(
    ("latitude", "longitude", "expected"),
    [
        (14.1175, 120.9620, True),
        (-90.0, -180.0, True),
        (90.0, 180.0, True),
        (90.1, 120.9620, False),
        (14.1175, 180.1, False),
        (float("nan"), 120.9620, False),
        (14.1175, inf, False),
    ],
)
def test_is_valid_coordinate_bounds_and_finiteness(
    latitude: float, longitude: float, expected: bool
) -> None:
    assert (
        is_valid_coordinate(latitude=latitude, longitude=longitude) is expected
    )
