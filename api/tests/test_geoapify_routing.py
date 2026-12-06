"""Offline tests for the Geoapify Routing client.

``httpx.MockTransport`` replaces the network. No test uses a credential or a live provider call.
"""

import asyncio
import json
import logging
from pathlib import Path
from typing import Any

import httpx
import pytest

from api.core.errors import AppError
from api.integrations.geoapify_routing import (
    GeoapifyRoutingClient,
    ProviderRoute,
)

FIXTURE_PATH = Path(__file__).parent / "fixtures" / "geoapify_route.json"
API_KEY = "test-placeholder-not-a-real-key"
ORIGIN = (14.1202458, 120.99860296217632)
DESTINATION = (14.12474240750571, 120.99860296217632)


def _payload() -> dict[str, Any]:
    return json.loads(FIXTURE_PATH.read_text(encoding="utf-8"))


def _run_route(
    transport: httpx.MockTransport, *, mode: str = "walk"
) -> ProviderRoute | None:
    async def run() -> ProviderRoute | None:
        async with httpx.AsyncClient(
            base_url="https://api.geoapify.com", transport=transport
        ) as http:
            client = GeoapifyRoutingClient(http, API_KEY)
            return await client.get_route(
                origin_latitude=ORIGIN[0],
                origin_longitude=ORIGIN[1],
                destination_latitude=DESTINATION[0],
                destination_longitude=DESTINATION[1],
                mode=mode,  # type: ignore[arg-type]
            )

    return asyncio.run(run())


def test_request_uses_documented_waypoints_mode_geojson_and_header_key() -> None:
    captured: dict[str, Any] = {}

    def handler(request: httpx.Request) -> httpx.Response:
        captured["method"] = request.method
        captured["path"] = request.url.path
        captured["params"] = dict(request.url.params)
        captured["api_key"] = request.headers["x-api-key"]
        captured["url_has_key"] = "apiKey" in request.url.params
        return httpx.Response(200, json=_payload())

    _run_route(httpx.MockTransport(handler), mode="drive")

    assert captured["method"] == "GET"
    assert captured["path"] == "/v1/routing"
    assert captured["params"]["waypoints"] == "14.1202458,120.9986030|14.1247424,120.9986030"
    assert captured["params"]["mode"] == "drive"
    assert captured["params"]["format"] == "geojson"
    assert captured["params"]["units"] == "metric"
    assert captured["api_key"] == API_KEY
    assert captured["url_has_key"] is False


def test_walking_uses_the_documented_walk_mode() -> None:
    captured: dict[str, str] = {}

    def handler(request: httpx.Request) -> httpx.Response:
        captured["mode"] = request.url.params["mode"]
        return httpx.Response(200, json=_payload())

    _run_route(httpx.MockTransport(handler), mode="walk")

    assert captured["mode"] == "walk"


def test_parses_distance_seconds_and_multiline_geometry() -> None:
    route = _run_route(
        httpx.MockTransport(lambda _request: httpx.Response(200, json=_payload()))
    )

    assert route is not None
    assert route.distance_meters == 4820.5
    assert route.duration_seconds == 915.2
    assert route.coordinates == (
        (120.9986, 14.1202),
        (120.9971, 14.1218),
        (120.9954, 14.1232),
    )


def test_flattens_multiple_provider_legs_in_order() -> None:
    payload = _payload()
    payload["features"][0]["geometry"]["coordinates"] = [
        [[120.99, 14.11], [120.991, 14.111]],
        [[120.992, 14.112], [120.993, 14.113]],
    ]

    route = _run_route(
        httpx.MockTransport(lambda _request: httpx.Response(200, json=payload))
    )

    assert route is not None
    assert route.coordinates == (
        (120.99, 14.11),
        (120.991, 14.111),
        (120.992, 14.112),
        (120.993, 14.113),
    )


def test_empty_features_means_no_route() -> None:
    route = _run_route(
        httpx.MockTransport(
            lambda _request: httpx.Response(
                200, json={"type": "FeatureCollection", "features": []}
            )
        )
    )

    assert route is None


def test_400_means_no_route_without_provider_text() -> None:
    route = _run_route(
        httpx.MockTransport(
            lambda _request: httpx.Response(
                400, json={"message": "Too long distance between locations."}
            )
        )
    )

    assert route is None


@pytest.mark.parametrize(
    "mutate",
    [
        lambda payload: payload["features"][0].pop("geometry"),
        lambda payload: payload["features"][0]["geometry"].__setitem__(
            "type", "LineString"
        ),
        lambda payload: payload["features"][0]["geometry"].__setitem__(
            "coordinates", []
        ),
        lambda payload: payload["features"][0]["geometry"].__setitem__(
            "coordinates", [[[120.99, 14.11]]]
        ),
        lambda payload: payload["features"][0]["geometry"].__setitem__(
            "coordinates", [[[200.0, 14.11], [120.99, 14.12]]]
        ),
        lambda payload: payload["features"][0]["properties"].__setitem__(
            "distance", -1
        ),
        lambda payload: payload["features"][0]["properties"].pop("time"),
    ],
)
def test_malformed_or_missing_geometry_is_a_provider_error(mutate: Any) -> None:
    payload = _payload()
    mutate(payload)

    with pytest.raises(AppError) as exc_info:
        _run_route(
            httpx.MockTransport(
                lambda _request: httpx.Response(200, json=payload)
            )
        )

    assert exc_info.value.code == "provider_error"
    assert exc_info.value.status_code == 502
    assert "provider" not in exc_info.value.message.lower()


def test_429_maps_to_quota_exceeded_without_provider_text() -> None:
    with pytest.raises(AppError) as exc_info:
        _run_route(
            httpx.MockTransport(
                lambda _request: httpx.Response(
                    429, json={"message": "Quota exceeded"}
                )
            )
        )

    assert exc_info.value.code == "quota_exceeded"
    assert exc_info.value.status_code == 429
    assert "Quota" not in exc_info.value.message


@pytest.mark.parametrize("status_code", [401, 403, 500, 503])
def test_auth_and_other_provider_failures_are_safe(
    status_code: int,
) -> None:
    with pytest.raises(AppError) as exc_info:
        _run_route(
            httpx.MockTransport(
                lambda _request: httpx.Response(
                    status_code, json={"message": "secret provider detail"}
                )
            )
        )

    assert exc_info.value.code == "provider_error"
    assert exc_info.value.status_code == 502
    assert "secret provider detail" not in exc_info.value.message
    assert API_KEY not in exc_info.value.message


def test_timeout_maps_to_provider_timeout() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        raise httpx.ReadTimeout("timed out", request=request)

    with pytest.raises(AppError) as exc_info:
        _run_route(httpx.MockTransport(handler))

    assert exc_info.value.code == "provider_timeout"
    assert exc_info.value.status_code == 504


def test_transport_failure_maps_to_provider_error() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        raise httpx.ConnectError("connection refused", request=request)

    with pytest.raises(AppError) as exc_info:
        _run_route(httpx.MockTransport(handler))

    assert exc_info.value.code == "provider_error"
    assert exc_info.value.status_code == 502


def test_client_logs_do_not_contain_coordinates_or_the_key(
    caplog: pytest.LogCaptureFixture,
) -> None:
    caplog.set_level(logging.DEBUG, logger="api.integrations.geoapify_routing")

    with pytest.raises(AppError):
        _run_route(
            httpx.MockTransport(
                lambda _request: httpx.Response(
                    500, json={"message": "nope"}
                )
            )
        )

    assert "14.1202458" not in caplog.text
    assert "120.9986030" not in caplog.text
    assert API_KEY not in caplog.text
