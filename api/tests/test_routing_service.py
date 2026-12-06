"""Unit tests for walking/driving route orchestration with a recording fake provider."""

import asyncio
from typing import Any

import pytest

from api.content.loader import load_boundary
from api.core.errors import AppError
from api.integrations.geoapify_routing import ProviderRoute
from api.schemas.routing import RouteRequest, TravelProfile
from api.services.routing import plan_route

ORIGIN_OUTSIDE = (14.1380464, 120.8554205)  # Alfonso, Cavite
ORIGIN_INSIDE = (14.1202458, 120.99860296217632)
DESTINATION_INSIDE = (14.1175347, 120.9619564)
DESTINATION_OUTSIDE = (14.1380464, 120.8554205)


class RecordingRouteClient:
    def __init__(
        self,
        route: ProviderRoute | None = None,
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


def _request(
    *,
    origin: tuple[float, float] = ORIGIN_OUTSIDE,
    destination: tuple[float, float] = DESTINATION_INSIDE,
    profile: TravelProfile = TravelProfile.WALKING,
) -> RouteRequest:
    return RouteRequest(
        origin={"latitude": origin[0], "longitude": origin[1]},
        destination={"latitude": destination[0], "longitude": destination[1]},
        profile=profile,
    )


def _plan(client: RecordingRouteClient, request: RouteRequest | None = None):
    return asyncio.run(
        plan_route(
            client=client,
            boundary=load_boundary(),
            request=request or _request(),
        )
    )


def test_walking_route_is_normalized_and_origin_may_be_outside_tagaytay() -> None:
    client = RecordingRouteClient(
        ProviderRoute(
            distance_meters=4820.5,
            duration_seconds=915.2,
            coordinates=((120.99, 14.11), (120.991, 14.111), (120.992, 14.112)),
        )
    )

    route = _plan(client)

    assert route.profile is TravelProfile.WALKING
    assert route.distance_meters == 4820.5
    assert route.duration_seconds == 915.2
    assert route.geometry.type == "LineString"
    assert route.geometry.coordinates == [
        (120.99, 14.11),
        (120.991, 14.111),
        (120.992, 14.112),
    ]
    assert route.attribution == [
        "© OpenStreetMap contributors",
        "Powered by Geoapify",
    ]
    assert client.calls[0]["mode"] == "walk"
    assert client.calls[0]["origin_latitude"] == ORIGIN_OUTSIDE[0]
    assert client.calls[0]["destination_latitude"] == DESTINATION_INSIDE[0]


def test_driving_profile_maps_to_drive_mode() -> None:
    client = RecordingRouteClient(
        ProviderRoute(
            distance_meters=12_000,
            duration_seconds=1800,
            coordinates=((120.99, 14.11), (120.992, 14.112)),
        )
    )

    route = _plan(
        client,
        _request(
            destination=DESTINATION_INSIDE,
            profile=TravelProfile.DRIVING,
        ),
    )

    assert route.profile is TravelProfile.DRIVING
    assert client.calls[0]["mode"] == "drive"


def test_destination_outside_tagaytay_is_rejected_before_the_provider_call() -> None:
    client = RecordingRouteClient()

    with pytest.raises(AppError) as exc_info:
        _plan(client, _request(destination=DESTINATION_OUTSIDE))

    assert exc_info.value.code == "out_of_scope"
    assert exc_info.value.status_code == 422
    assert client.calls == []


def test_no_provider_route_is_no_results() -> None:
    with pytest.raises(AppError) as exc_info:
        _plan(RecordingRouteClient(None))

    assert exc_info.value.code == "no_results"
    assert exc_info.value.status_code == 404
    assert "provider" not in exc_info.value.message.lower()


def test_provider_errors_propagate_unchanged() -> None:
    error = AppError(
        code="provider_timeout",
        message="Route calculation took too long. Please try again.",
        status_code=504,
    )

    with pytest.raises(AppError) as exc_info:
        _plan(RecordingRouteClient(error=error))

    assert exc_info.value is error


def test_single_position_geometry_is_rejected_by_the_contract() -> None:
    client = RecordingRouteClient(
        ProviderRoute(
            distance_meters=10,
            duration_seconds=5,
            coordinates=((120.99, 14.11),),
        )
    )

    with pytest.raises(ValueError):
        _plan(client)


def test_origin_inside_tagaytay_is_still_accepted() -> None:
    client = RecordingRouteClient(
        ProviderRoute(
            distance_meters=500,
            duration_seconds=300,
            coordinates=((120.99, 14.11), (120.992, 14.112)),
        )
    )

    route = _plan(client, _request(origin=ORIGIN_INSIDE))

    assert route.profile is TravelProfile.WALKING
