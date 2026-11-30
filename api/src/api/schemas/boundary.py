"""Validated shape of the checked-in boundary GeoJSON.

Only the fields the backend relies on are required; the file may carry extra OSM tags in
``properties`` because models ignore unknown fields by default.
"""

from typing import Annotated, Literal

from pydantic import BaseModel, Field

Position = list[float]
LinearRing = list[Position]


class BoundaryProperties(BaseModel):
    name: str
    official_name: str | None = None
    admin_level: int | None = None
    source: str
    osm_type: str
    osm_id: int
    osm_version: int | None = None
    retrieved: str
    licence: str
    attribution: str


class PolygonGeometry(BaseModel):
    type: Literal["Polygon"]
    coordinates: list[LinearRing] = Field(
        description="Rings in GeoJSON order: exterior ring first, then holes. Positions are "
        "[longitude, latitude]."
    )


class MultiPolygonGeometry(BaseModel):
    type: Literal["MultiPolygon"]
    coordinates: list[list[LinearRing]]


Geometry = Annotated[
    PolygonGeometry | MultiPolygonGeometry, Field(discriminator="type")
]


class BoundaryFeature(BaseModel):
    type: Literal["Feature"]
    properties: BoundaryProperties
    geometry: Geometry


class BoundaryCollection(BaseModel):
    type: Literal["FeatureCollection"]
    features: list[BoundaryFeature] = Field(min_length=1)
