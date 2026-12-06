"""API tests for ``POST /api/v1/routes`` with an injected fake provider."""

import json
from collections.abc import Iterator
from typing import Any

import pytest
from fastapi.testclient import TestClient

from api.core.errors import AppError
from api.integrations.geoapify_routing import ProviderRoute
from api.main import app
from api.routers.routing import get_routing_client

ORIGIN_OUTSIDE = {"latitude": 14.1380464, "longitude": 120.8554205}
ORIGIN_INSIDE = {"latitude": 14.1202458, "longitude": 120.99860296217632}
DESTINATION_INSIDE = {"latitude": 14.1175347, "longitude": 120.9619564}
DESTINATION_OUTSIDE = {"latitude": 14.1380464, "longitude": 120.8554205}

ROUTE = ProviderRoute(
    distance_meters=4820.5,
    duration_seconds=915.2,
    coordinates=((120.9986, 14.1202), (120.9971, 14.1218)),
)


class FakeRoutingClient:
    def __init__(
        self,
        route: ProviderRoute | None = ROUTE,
        *,
        error: AppError | None = None,
    ) -> None:
        self.route = route
        self.error = error
        self.calls: list[dict[str, Any]] = []

    async def get_route(self, **kwargs: Any) -> ProviderRoute | None:
        self.calls.append(kwargs)
        if self.error is not None:
            raise self.error
        return self.route


@pytest.fixture
def fake_client() -> FakeRoutingClient:
    return FakeRoutingClient()


@pytest.fixture
def api(fake_client: FakeRoutingClient) -> Iterator[TestClient]:
    app.dependency_overrides[get_routing_client] = lambda: fake_client
    try:
        with TestClient(app) as test_client:
            yield test_client
    finally:
        app.dependency_overrides.clear()


def _body(
    *,
    origin: dict[str, float] = ORIGIN_OUTSIDE,
    destination: dict[str, float] = DESTINATION_INSIDE,
    profile: str = "walking",
) -> dict[str, Any]:
    return {
        "origin": dict(origin),
        "destination": dict(destination),
        "profile": profile,
    }


def test_walking_route_returns_normalized_distance_duration_and_line_string(
    api: TestClient, fake_client: FakeRoutingClient
) -> None:
    response = api.post("/api/v1/routes", json=_body())

    assert response.status_code == 200
    body = response.json()
    assert body == {
        "profile": "walking",
        "distance_meters": 4820.5,
        "duration_seconds": 915.2,
        "geometry": {
            "type": "LineString",
            "coordinates": [[120.9986, 14.1202], [120.9971, 14.1218]],
        },
        "attribution": ["© OpenStreetMap contributors", "Powered by Geoapify"],
    }
    assert fake_client.calls[0]["mode"] == "walk"
    assert "x-api-key" not in response.text.lower()
    assert "apiKey" not in response.text


def test_driving_route_uses_drive_mode(
    api: TestClient, fake_client: FakeRoutingClient
) -> None:
    response = api.post("/api/v1/routes", json=_body(profile="driving"))

    assert response.status_code == 200
    assert response.json()["profile"] == "driving"
    assert fake_client.calls[0]["mode"] == "drive"


def test_origin_outside_tagaytay_is_allowed(
    api: TestClient, fake_client: FakeRoutingClient
) -> None:
    response = api.post("/api/v1/routes", json=_body(origin=ORIGIN_OUTSIDE))

    assert response.status_code == 200
    assert fake_client.calls[0]["origin_latitude"] == ORIGIN_OUTSIDE["latitude"]


def test_destination_outside_tagaytay_is_rejected_without_a_provider_call(
    api: TestClient, fake_client: FakeRoutingClient
) -> None:
    response = api.post(
        "/api/v1/routes", json=_body(destination=DESTINATION_OUTSIDE)
    )

    assert response.status_code == 422
    body = response.json()
    assert body["error"]["code"] == "out_of_scope"
    assert body["error"]["details"]["supported_area"] == "Tagaytay City"
    assert fake_client.calls == []


@pytest.mark.parametrize("profile", ["transit", "", "WALKING", "bike"])
def test_unknown_profiles_are_invalid_requests(
    api: TestClient, fake_client: FakeRoutingClient, profile: str
) -> None:
    response = api.post("/api/v1/routes", json=_body(profile=profile))

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "invalid_request"
    assert fake_client.calls == []


@pytest.mark.parametrize(
    "origin",
    [
        {"latitude": 91, "longitude": 120.9},
        {"latitude": -91, "longitude": 120.9},
        {"latitude": 14.1, "longitude": 181},
        {"latitude": 14.1, "longitude": -181},
    ],
)
def test_out_of_range_coordinates_are_invalid_requests(
    api: TestClient, fake_client: FakeRoutingClient, origin: dict[str, float]
) -> None:
    response = api.post("/api/v1/routes", json=_body(origin=origin))

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "invalid_request"
    assert fake_client.calls == []


@pytest.mark.parametrize("non_finite", [float("nan"), float("inf"), float("-inf")])
def test_non_finite_coordinates_are_invalid_requests(
    api: TestClient, fake_client: FakeRoutingClient, non_finite: float
) -> None:
    payload = _body()
    payload["origin"]["latitude"] = non_finite

    response = api.post(
        "/api/v1/routes",
        content=json.dumps(payload, allow_nan=True),
        headers={"content-type": "application/json"},
    )

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "invalid_request"
    assert fake_client.calls == []


def test_missing_or_extra_fields_are_rejected(
    api: TestClient, fake_client: FakeRoutingClient
) -> None:
    missing = api.post(
        "/api/v1/routes",
        json={"origin": ORIGIN_INSIDE, "profile": "walking"},
    )
    extra = api.post(
        "/api/v1/routes",
        json={**_body(), "apiKey": "must-not-be-accepted"},
    )

    assert missing.status_code == 422
    assert extra.status_code == 422
    assert fake_client.calls == []


def test_no_route_is_no_results(
    api: TestClient, fake_client: FakeRoutingClient
) -> None:
    fake_client.route = None

    response = api.post("/api/v1/routes", json=_body())

    assert response.status_code == 404
    body = response.json()
    assert body["error"]["code"] == "no_results"
    assert "provider" not in body["error"]["message"].lower()


def test_quota_is_mapped_without_provider_text(
    api: TestClient, fake_client: FakeRoutingClient
) -> None:
    fake_client.error = AppError(
        code="quota_exceeded",
        message="The route service has reached its usage limit.",
        status_code=429,
    )

    response = api.post("/api/v1/routes", json=_body())

    assert response.status_code == 429
    assert response.json()["error"]["code"] == "quota_exceeded"
    assert "Geoapify" not in response.text


def test_timeout_and_provider_failure_are_mapped(
    api: TestClient, fake_client: FakeRoutingClient
) -> None:
    fake_client.error = AppError(
        code="provider_timeout",
        message="Route calculation took too long. Please try again.",
        status_code=504,
    )
    timeout = api.post("/api/v1/routes", json=_body())

    fake_client.error = AppError(
        code="provider_error",
        message="Route calculation is temporarily unavailable. Please try again.",
        status_code=502,
    )
    failure = api.post("/api/v1/routes", json=_body())

    assert timeout.status_code == 504
    assert timeout.json()["error"]["code"] == "provider_timeout"
    assert failure.status_code == 502
    assert failure.json()["error"]["code"] == "provider_error"
