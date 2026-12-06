"""Geoapify Routing client for one origin-to-destination route.

Verified against Geoapify's official Routing API documentation and OpenAPI 3.1 specification on
2026-12-06:

- ``GET /v1/routing`` takes ``waypoints`` as ``latitude,longitude`` pairs separated by ``|`` and a
  required ``mode``. The supported app modes are ``walk`` and ``drive``.
- ``format=geojson`` is the documented default. A successful response is a ``FeatureCollection``
  with one route ``Feature`` whose ``geometry`` is a ``MultiLineString`` of ``[lon, lat]``
  positions.
- With ``units=metric`` (the default), ``properties.distance`` is in meters and
  ``properties.time`` is in seconds.
- ``400`` means invalid parameters or a waypoint pair beyond the mode distance limit; ``401``
  means a missing/invalid key; ``429`` means rate limit or quota exceeded; ``500`` is a gateway
  error.

The client owns URL construction, provider parsing, and error translation. It never logs the API
key or the waypoint coordinates, and the key is sent in the documented ``x-api-key`` header rather
than in the URL.
"""

import logging
import math
from dataclasses import dataclass
from typing import Literal

import httpx
from pydantic import BaseModel, ValidationError

from api.core.errors import AppError

logger = logging.getLogger(__name__)

ROUTING_PATH = "/v1/routing"
ROUTING_PROVIDER_ERROR_MESSAGE = (
    "Route calculation is temporarily unavailable. Please try again."
)
ROUTING_PROVIDER_TIMEOUT_MESSAGE = "Route calculation took too long. Please try again."
ROUTING_QUOTA_MESSAGE = (
    "The route service has reached its usage limit. Please try again later."
)
NO_ROUTE_MESSAGE = "No route could be found for this travel profile."

ProviderTravelMode = Literal["walk", "drive"]


@dataclass(frozen=True, slots=True)
class ProviderRoute:
    """The provider route values the app needs, using GeoJSON coordinate order."""

    distance_meters: float
    duration_seconds: float
    coordinates: tuple[tuple[float, float], ...]


class _RouteProperties(BaseModel):
    distance: float
    time: float
    mode: str | None = None
    units: str | None = None


class _MultiLineStringGeometry(BaseModel):
    type: Literal["MultiLineString"]
    coordinates: list[list[tuple[float, float]]]


class _RouteFeature(BaseModel):
    type: Literal["Feature"]
    geometry: _MultiLineStringGeometry
    properties: _RouteProperties


class _RouteFeatureCollection(BaseModel):
    type: Literal["FeatureCollection"]
    features: list[_RouteFeature]


def _provider_error(
    status_code: int, *, message: str = ROUTING_PROVIDER_ERROR_MESSAGE
) -> AppError:
    if status_code == 429:
        return AppError(
            code="quota_exceeded", message=ROUTING_QUOTA_MESSAGE, status_code=429
        )
    return AppError(code="provider_error", message=message, status_code=502)


def _finite_non_negative(value: float) -> bool:
    return math.isfinite(value) and value >= 0


def _flatten_geometry(
    geometry: _MultiLineStringGeometry,
) -> tuple[tuple[float, float], ...]:
    """Flatten provider legs into one ordered LineString.

    Geoapify returns one line per leg. The app requests exactly two waypoints, so there is normally
    one line; flattening keeps the response useful if the provider returns multiple legs. Invalid
    positions reject the whole route instead of drawing a partly invented path.
    """
    coordinates: list[tuple[float, float]] = []
    for line in geometry.coordinates:
        for longitude, latitude in line:
            if not math.isfinite(longitude) or not math.isfinite(latitude):
                raise ValueError("non-finite route position")
            if not -180 <= longitude <= 180 or not -90 <= latitude <= 90:
                raise ValueError("out-of-range route position")
            coordinates.append((longitude, latitude))
    if len(coordinates) < 2:
        raise ValueError("route geometry has fewer than two positions")
    return tuple(coordinates)


class GeoapifyRoutingClient:
    """Async client for one Geoapify route, sharing the process-wide HTTP client."""

    def __init__(self, http: httpx.AsyncClient, api_key: str) -> None:
        self._http = http
        self._api_key = api_key

    async def get_route(
        self,
        *,
        origin_latitude: float,
        origin_longitude: float,
        destination_latitude: float,
        destination_longitude: float,
        mode: ProviderTravelMode,
    ) -> ProviderRoute | None:
        """Calculate one route, or return ``None`` when the provider has no route.

        Coordinates are formatted with a fixed precision that preserves roughly centimeter-level
        input. They are never included in log messages.
        """
        waypoints = (
            f"{origin_latitude:.7f},{origin_longitude:.7f}|"
            f"{destination_latitude:.7f},{destination_longitude:.7f}"
        )
        try:
            response = await self._http.get(
                ROUTING_PATH,
                params={
                    "waypoints": waypoints,
                    "mode": mode,
                    "format": "geojson",
                    "units": "metric",
                },
                headers={"x-api-key": self._api_key},
            )
        except httpx.TimeoutException as exc:
            logger.warning("Geoapify Routing timed out")
            raise AppError(
                code="provider_timeout",
                message=ROUTING_PROVIDER_TIMEOUT_MESSAGE,
                status_code=504,
            ) from exc
        except httpx.HTTPError as exc:
            logger.warning(
                "Geoapify Routing transport error type=%s", type(exc).__name__
            )
            raise _provider_error(502) from exc

        if response.status_code == 400:
            # A 400 covers invalid parameters or a waypoint pair beyond the travel-mode distance
            # limit. Our request parameters are validated, so this is a normal no-route outcome.
            logger.info("Geoapify Routing unavailable status=400")
            return None
        if response.status_code != 200:
            logger.warning("Geoapify Routing status=%s", response.status_code)
            raise _provider_error(response.status_code)

        try:
            collection = _RouteFeatureCollection.model_validate(response.json())
        except (ValueError, ValidationError) as exc:
            logger.error(
                "Malformed Geoapify Routing payload type=%s", type(exc).__name__
            )
            raise _provider_error(502) from exc

        if not collection.features:
            return None

        properties = collection.features[0].properties
        if not _finite_non_negative(
            properties.distance
        ) or not _finite_non_negative(properties.time):
            logger.error("Malformed Geoapify Routing payload: invalid totals")
            raise _provider_error(502)

        try:
            coordinates = _flatten_geometry(collection.features[0].geometry)
        except ValueError as exc:
            logger.error("Malformed Geoapify Routing payload: invalid geometry")
            raise _provider_error(502) from exc

        return ProviderRoute(
            distance_meters=properties.distance,
            duration_seconds=properties.time,
            coordinates=coordinates,
        )
