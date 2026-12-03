"""Offline tests for the Geoapify Places client.

``httpx.MockTransport`` replaces the network, so these tests assert the outgoing request shape and
the parsing/error behavior without a credential or a live provider call.
"""

import asyncio
import json
from pathlib import Path
from typing import Any

import httpx
import pytest

from api.core.errors import AppError
from api.integrations.geoapify import GeoapifyPlacesClient, ProviderPlace

FIXTURE_PATH = Path(__file__).parent / "fixtures" / "geoapify_places.json"
API_KEY = "test-placeholder-not-a-real-key"
# polygons → rings → (longitude, latitude) positions
SMALL_POLYGON = (
    (
        (
            (120.9, 14.1),
            (120.97, 14.1),
            (120.97, 14.2),
            (120.9, 14.1),
        ),
    ),
)


def _fixture_payload() -> dict[str, Any]:
    return json.loads(FIXTURE_PATH.read_text(encoding="utf-8"))


def _run_search(
    transport: httpx.MockTransport,
    *,
    categories: tuple[str, ...] = ("catering.cafe",),
    name: str | None = "Picnic Grove",
    limit: int = 20,
    bias: tuple[float, float] | None = None,
) -> tuple[ProviderPlace, ...]:
    async def run() -> tuple[ProviderPlace, ...]:
        async with httpx.AsyncClient(
            base_url="https://api.geoapify.com", transport=transport
        ) as http:
            client = GeoapifyPlacesClient(http, API_KEY)
            return await client.search_places(
                categories=categories,
                polygons=SMALL_POLYGON,
                name=name,
                limit=limit,
                bias=bias,
            )

    return asyncio.run(run())


def test_request_body_contains_categories_polygon_filter_name_and_limit() -> None:
    captured: dict[str, Any] = {}

    def handler(request: httpx.Request) -> httpx.Response:
        captured["method"] = request.method
        captured["path"] = request.url.path
        captured["api_key"] = request.headers["x-api-key"]
        captured["params"] = dict(request.url.params)
        captured["body"] = json.loads(request.content)
        return httpx.Response(200, json=_fixture_payload())

    _run_search(
        httpx.MockTransport(handler),
        categories=("catering.cafe", "tourism.attraction"),
        name="Picnic Grove",
        limit=7,
        bias=(120.9619564, 14.1175347),
    )

    assert captured["method"] == "POST"
    assert captured["path"] == "/v2/places"
    assert captured["api_key"] == API_KEY
    assert "apiKey" not in captured["params"]
    body = captured["body"]
    assert body["categories"] == ["catering.cafe", "tourism.attraction"]
    assert body["name"] == "Picnic Grove"
    assert body["limit"] == 7
    assert body["bias"] == {
        "type": "proximity",
        "lon": 120.9619564,
        "lat": 14.1175347,
    }
    geometry = body["filter"]["geometry"]
    assert body["filter"]["type"] == "polygon"
    assert geometry["type"] == "Polygon"
    # GeoJSON positions are [longitude, latitude]; the boundary tuples are already in that order.
    assert geometry["coordinates"][0][0] == [120.9, 14.1]


def test_omits_optional_name_and_bias_when_not_supplied() -> None:
    captured: dict[str, Any] = {}

    def handler(request: httpx.Request) -> httpx.Response:
        captured["body"] = json.loads(request.content)
        return httpx.Response(200, json=_fixture_payload())

    _run_search(httpx.MockTransport(handler), name=None, bias=None)

    assert "name" not in captured["body"]
    assert "bias" not in captured["body"]


def test_nearby_style_search_omits_name_but_sends_proximity_bias() -> None:
    captured: dict[str, Any] = {}

    def handler(request: httpx.Request) -> httpx.Response:
        captured["body"] = json.loads(request.content)
        return httpx.Response(200, json=_fixture_payload())

    _run_search(
        httpx.MockTransport(handler),
        name=None,
        bias=(120.9619564, 14.1175347),
    )

    assert "name" not in captured["body"]
    assert captured["body"]["bias"] == {
        "type": "proximity",
        "lon": 120.9619564,
        "lat": 14.1175347,
    }


def test_parses_features_into_provider_places() -> None:
    transport = httpx.MockTransport(
        lambda _request: httpx.Response(200, json=_fixture_payload())
    )

    places = _run_search(transport)

    assert len(places) == 2
    inside = places[0]
    assert inside.provider_place_id == "test-place-olivarez"
    assert inside.name == "Olivarez Plaza"
    assert inside.categories == (
        "commercial.shopping_mall",
        "commercial",
    )
    assert inside.address.startswith("Tagaytay - Nasugbu Hwy")
    assert (inside.longitude, inside.latitude) == (120.9619564, 14.1175347)
    assert inside.distance_meters == 42.5


def test_empty_feature_collection_is_not_an_error() -> None:
    transport = httpx.MockTransport(
        lambda _request: httpx.Response(
            200, json={"type": "FeatureCollection", "features": []}
        )
    )

    assert _run_search(transport) == ()


def test_429_maps_to_quota_exceeded() -> None:
    transport = httpx.MockTransport(
        lambda _request: httpx.Response(429, json={"message": "Too many requests"})
    )

    with pytest.raises(AppError) as exc_info:
        _run_search(transport)

    assert exc_info.value.code == "quota_exceeded"
    assert exc_info.value.status_code == 429
    assert "Too many requests" not in exc_info.value.message


@pytest.mark.parametrize("status_code", [400, 401, 500, 503])
def test_other_non_200_statuses_map_to_provider_error(status_code: int) -> None:
    transport = httpx.MockTransport(
        lambda _request: httpx.Response(status_code, json={"message": "provider detail"})
    )

    with pytest.raises(AppError) as exc_info:
        _run_search(transport)

    assert exc_info.value.code == "provider_error"
    assert exc_info.value.status_code == 502
    assert "provider detail" not in exc_info.value.message


def test_timeout_maps_to_provider_timeout() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        raise httpx.ReadTimeout("timed out", request=request)

    with pytest.raises(AppError) as exc_info:
        _run_search(httpx.MockTransport(handler))

    assert exc_info.value.code == "provider_timeout"
    assert exc_info.value.status_code == 504


def test_transport_failure_maps_to_provider_error() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        raise httpx.ConnectError("connection refused", request=request)

    with pytest.raises(AppError) as exc_info:
        _run_search(httpx.MockTransport(handler))

    assert exc_info.value.code == "provider_error"
    assert exc_info.value.status_code == 502


@pytest.mark.parametrize(
    "payload",
    [
        {"type": "FeatureCollection", "features": [{"type": "Feature"}]},
        {
            "type": "FeatureCollection",
            "features": [
                {
                    "type": "Feature",
                    "properties": {"place_id": "", "name": "No id"},
                    "geometry": {"type": "Point", "coordinates": [120.96, 14.11]},
                }
            ],
        },
        {
            "type": "FeatureCollection",
            "features": [
                {
                    "type": "Feature",
                    "properties": {"place_id": "missing-coordinates"},
                    "geometry": {"type": "Point"},
                }
            ],
        },
        {
            "type": "FeatureCollection",
            "features": [
                {
                    "type": "Feature",
                    "properties": {"place_id": "unexpected-geometry"},
                    "geometry": {
                        "type": "Polygon",
                        "coordinates": [[[120.96, 14.11], [120.97, 14.11]]],
                    },
                }
            ],
        },
        {"type": "not-a-collection"},
    ],
)
def test_malformed_payload_maps_to_provider_error(payload: dict[str, Any]) -> None:
    transport = httpx.MockTransport(lambda _request: httpx.Response(200, json=payload))

    with pytest.raises(AppError) as exc_info:
        _run_search(transport)

    assert exc_info.value.code == "provider_error"
    assert exc_info.value.status_code == 502
