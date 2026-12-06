"""App-owned walking and driving route contracts.

The client sends WGS84 coordinates and an app travel profile. The provider mode names and raw
GeoJSON stay behind the integration boundary. No route is cached or persisted.
"""

import math
from enum import StrEnum
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator


class TravelProfile(StrEnum):
    """The two travel profiles the app supports."""

    WALKING = "walking"
    DRIVING = "driving"


class RouteCoordinate(BaseModel):
    """A finite WGS84 coordinate. Origins may be outside Tagaytay; destinations may not."""

    model_config = ConfigDict(extra="forbid")

    latitude: float = Field(
        ge=-90,
        le=90,
        allow_inf_nan=False,
        description="WGS84 latitude in decimal degrees.",
        examples=[14.1247424],
    )
    longitude: float = Field(
        ge=-180,
        le=180,
        allow_inf_nan=False,
        description="WGS84 longitude in decimal degrees.",
        examples=[120.998603],
    )


class RouteRequest(BaseModel):
    """A route request between one origin and one Tagaytay destination."""

    model_config = ConfigDict(extra="forbid")

    origin: RouteCoordinate
    destination: RouteCoordinate
    profile: TravelProfile


class RouteGeometry(BaseModel):
    """A validated GeoJSON LineString with ``[longitude, latitude]`` positions."""

    type: Literal["LineString"] = "LineString"
    coordinates: list[tuple[float, float]] = Field(
        description="At least two GeoJSON positions in longitude, latitude order."
    )

    @field_validator("coordinates")
    @classmethod
    def _valid_line(
        cls, coordinates: list[tuple[float, float]]
    ) -> list[tuple[float, float]]:
        if len(coordinates) < 2:
            raise ValueError("Route geometry needs at least two positions.")
        for longitude, latitude in coordinates:
            if not math.isfinite(longitude) or not math.isfinite(latitude):
                raise ValueError("Route geometry contains a non-finite position.")
            if not -180 <= longitude <= 180 or not -90 <= latitude <= 90:
                raise ValueError("Route geometry contains an invalid WGS84 position.")
        return coordinates


class RouteResponse(BaseModel):
    """One provider-calculated route plus the attribution the client must display."""

    profile: TravelProfile
    distance_meters: float = Field(
        ge=0,
        allow_inf_nan=False,
        description="Provider-calculated route distance in meters.",
        examples=[4820.5],
    )
    duration_seconds: float = Field(
        ge=0,
        allow_inf_nan=False,
        description="Provider-calculated estimated travel time in seconds.",
        examples=[915.2],
    )
    geometry: RouteGeometry
    attribution: list[str] = Field(
        description="Credits required when displaying this route.",
        examples=[["© OpenStreetMap contributors", "Powered by Geoapify"]],
    )
