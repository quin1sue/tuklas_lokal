
"""Geoapify Places and Place Details client.

Verified against Geoapify's official documentation and its current OpenAPI specifications on
2026-11-29:

- ``POST /v2/places`` accepts ``categories``, an inline polygon ``filter``, ``name``, ``limit``,
  ``offset``, ``lang``, and a proximity ``bias`` in the JSON body.
- ``GET /v2/place-details`` takes exactly one lookup method. We use ``id`` — the ``place_id``
  returned by Places search — with ``features`` omitted so the documented default (``details``)
  applies. The response is a GeoJSON ``FeatureCollection`` whose ``properties`` include
  ``place_id``, address fields, ``lat``/``lon``, ``categories``, and optional ``website``,
  ``opening_hours``, ``description``, and ``wiki_and_media``. The documented
  ``wiki_and_media.image`` is a single optional image URL; no image is guaranteed.
- Geoapify documents no ``404`` for Place Details. A ``400`` means an invalid lookup parameter or
  unavailable place identifier, so it is translated to our ``no_results`` outcome.

The client owns provider URL construction, timeouts, payload parsing, and provider error
translation. It does not decide whether a place is inside Tagaytay: that rule stays in
``services/place_details.py``.
"""

import logging
from dataclasses import dataclass
from typing import Literal

import httpx
from pydantic import BaseModel, Field, ValidationError, field_validator

from api.core.errors import AppError

logger = logging.getLogger(__name__)

GEOAPIFY_BASE_URL = "https://api.geoapify.com"
PLACES_PATH = "/v2/places"
PLACE_DETAILS_PATH = "/v2/place-details"

CONNECT_TIMEOUT_SECONDS = 5.0
READ_TIMEOUT_SECONDS = 20.0

PROVIDER_ERROR_MESSAGE = "Place search is temporarily unavailable. Please try again."
PROVIDER_TIMEOUT_MESSAGE = "Place search took too long. Please try again."
DETAILS_PROVIDER_ERROR_MESSAGE = (
    "Place details are temporarily unavailable. Please try again."
)
DETAILS_PROVIDER_TIMEOUT_MESSAGE = "Place details took too long. Please try again."
QUOTA_EXCEEDED_MESSAGE = (
    "The place service has reached its usage limit. Please try again later."
)

RingCoordinates = tuple[tuple[float, float], ...]
PolygonCoordinates = tuple[RingCoordinates, ...]


@dataclass(frozen=True, slots=True)
class ProviderPlace:
    """One parsed Geoapify feature, reduced to the fields the app can rely on."""

    provider_place_id: str
    name: str | None
    categories: tuple[str, ...]
    address: str | None
    latitude: float
    longitude: float
    distance_meters: float | None


@dataclass(frozen=True, slots=True)
class ProviderPlaceImage:
    """Optional image metadata attached to one provider place.

    ``image`` is a provider-supplied URL, not necessarily a direct image file. Raw values remain here
    so the service can reject unsafe schemes and decide what attribution is safe to expose.
    """

    url: str
    source_reference: str | None = None
    attribution: str | None = None
    source_url: str | None = None
    license: str | None = None


@dataclass(frozen=True, slots=True)
class ProviderPlaceDetail:
    """One parsed Place Details feature, reduced to documented, useful fields.

    Coordinates are required: the service cannot enforce Tagaytay scope without them, and the
    documented ``details`` response supplies ``lat``/``lon``. Optional fields stay optional; no
    provider value is invented or derived.
    """

    provider_place_id: str
    name: str | None
    categories: tuple[str, ...]
    address: str | None
    latitude: float
    longitude: float
    website: str | None
    opening_hours: str | None
    description: str | None
    image: ProviderPlaceImage | None = None


class _Datasource(BaseModel):
    attribution: str | None = None
    license: str | None = None
    url: str | None = None

    @field_validator("attribution", "license", "url", mode="before")
    @classmethod
    def _only_usable_strings(cls, value: object) -> str | None:
        if not isinstance(value, str):
            return None
        stripped = value.strip()
        return stripped or None


class _WikiAndMedia(BaseModel):
    """The documented Wikimedia-related fields. Values are references, not guaranteed URLs."""

    image: str | None = None
    wikimedia_commons: str | None = None

    @field_validator("image", "wikimedia_commons", mode="before")
    @classmethod
    def _only_usable_strings(cls, value: object) -> str | None:
        if not isinstance(value, str):
            return None
        stripped = value.strip()
        return stripped or None


def _sanitize_wiki_and_media(value: object) -> object:
    """Ignore malformed optional media metadata instead of failing the whole place."""
    if value is None:
        return None
    if not isinstance(value, dict):
        return None
    return {
        key: raw
        for key, raw in value.items()
        if key in {"image", "wikimedia_commons"}
        and isinstance(raw, str)
        and raw.strip()
    }


def _sanitize_datasource(value: object) -> object:
    """Keep only string attribution fields; malformed optional metadata stays non-fatal."""
    if value is None:
        return None
    if not isinstance(value, dict):
        return None
    return {
        key: raw
        for key, raw in value.items()
        if key in {"attribution", "license", "url"}
        and isinstance(raw, str)
        and raw.strip()
    }


class _Properties(BaseModel):
    place_id: str = Field(min_length=1)
    name: str | None = None
    categories: list[str] = Field(default_factory=list)
    formatted: str | None = None
    address_line1: str | None = None
    distance: float | None = None
    datasource: _Datasource | None = None


class _PointGeometry(BaseModel):
    type: Literal["Point"]
    coordinates: tuple[float, float]


class _Feature(BaseModel):
    type: Literal["Feature"]
    properties: _Properties
    geometry: _PointGeometry


class _FeatureCollection(BaseModel):
    type: Literal["FeatureCollection"]
    features: list[_Feature]


class _DetailProperties(BaseModel):
    """Documented Place Details properties we consume.

    ``geometry`` is deliberately not modelled: the details feature can return Polygon or other
    geometry types, and the documented authoritative point is ``properties.lat``/``lon``. Extra
    provider fields are ignored rather than becoming part of our contract.
    """

    place_id: str = Field(min_length=1)
    name: str | None = None
    categories: list[str] = Field(default_factory=list)
    formatted: str | None = None
    address_line1: str | None = None
    lat: float | None = Field(default=None, ge=-90, le=90)
    lon: float | None = Field(default=None, ge=-180, le=180)
    website: str | None = None
    opening_hours: str | None = None
    description: str | None = None
    wiki_and_media: _WikiAndMedia | None = None
    datasource: _Datasource | None = None

    @field_validator("wiki_and_media", mode="before")
    @classmethod
    def _tolerate_malformed_media(cls, value: object) -> object:
        return _sanitize_wiki_and_media(value)

    @field_validator("datasource", mode="before")
    @classmethod
    def _tolerate_malformed_datasource(cls, value: object) -> object:
        return _sanitize_datasource(value)


class _DetailFeature(BaseModel):
    type: Literal["Feature"]
    properties: _DetailProperties


class _DetailFeatureCollection(BaseModel):
    type: Literal["FeatureCollection"]
    features: list[_DetailFeature]


def _geometry_payload(polygons: tuple[PolygonCoordinates, ...]) -> dict[str, object]:
    """Convert app-owned boundary tuples into an inline GeoJSON geometry.

    Positions are already ``(longitude, latitude)`` tuples in the boundary artifact, so no coordinate
    swap is needed here. A single polygon is sent as ``Polygon``; a boundary with islands becomes a
    ``MultiPolygon``. Geoapify's documented limits (10,000 positions, 100 rings) are comfortably
    above the checked-in Tagaytay artifact (579 positions, 1 ring).
    """
    if len(polygons) == 1:
        return {
            "type": "Polygon",
            "coordinates": [
                [[longitude, latitude] for longitude, latitude in ring]
                for ring in polygons[0]
            ],
        }

    return {
        "type": "MultiPolygon",
        "coordinates": [
            [
                [[longitude, latitude] for longitude, latitude in ring]
                for ring in polygon
            ]
            for polygon in polygons
        ],
    }


def _provider_error(
    status_code: int, *, message: str = PROVIDER_ERROR_MESSAGE
) -> AppError:
    if status_code == 429:
        return AppError(
            code="quota_exceeded",
            message=QUOTA_EXCEEDED_MESSAGE,
            status_code=429,
        )
    return AppError(code="provider_error", message=message, status_code=502)


class GeoapifyPlacesClient:
    """Async client for Geoapify Places search and Place Details.

    Both operations share the process-wide ``httpx.AsyncClient``. Place Details can use a separate
    credential when one is configured, but falls back to the Places key because a Geoapify project
    key works with every Geoapify API.
    """

    def __init__(
        self,
        http: httpx.AsyncClient,
        api_key: str,
        *,
        place_details_api_key: str | None = None,
    ) -> None:
        self._http = http
        self._api_key = api_key
        self._place_details_api_key = place_details_api_key or api_key

    async def search_places(
        self,
        *,
        categories: tuple[str, ...],
        polygons: tuple[PolygonCoordinates, ...],
        name: str | None,
        limit: int,
        bias: tuple[float, float] | None,
    ) -> tuple[ProviderPlace, ...]:
        """Search places inside the supplied boundary.

        ``bias`` is ``(longitude, latitude)`` or ``None``. It only reorders results; the polygon
        filter is what excludes places outside the supported area.
        """
        body: dict[str, object] = {
            "categories": list(categories),
            "filter": {"type": "polygon", "geometry": _geometry_payload(polygons)},
            "limit": limit,
        }

        if name is not None:
            body["name"] = name

        if bias is not None:
            longitude, latitude = bias
            body["bias"] = {"type": "proximity", "lon": longitude, "lat": latitude}

        try:
            response = await self._http.post(
                PLACES_PATH,
                headers={"x-api-key": self._api_key},
                json=body,
            )
        except httpx.TimeoutException as exc:
            logger.warning(
                "Geoapify Places timed out type=%s",
                type(exc).__name__,
            )
            raise AppError(
                code="provider_timeout",
                message=PROVIDER_TIMEOUT_MESSAGE,
                status_code=504,
            ) from exc
        except httpx.HTTPError as exc:
            logger.warning(
                "Geoapify Places transport error type=%s",
                type(exc).__name__,
            )
            raise _provider_error(502) from exc

        if response.status_code != 200:
            logger.warning("Geoapify Places status=%s", response.status_code)
            raise _provider_error(response.status_code)

        try:
            collection = _FeatureCollection.model_validate(response.json())
        except (ValueError, ValidationError) as exc:
            logger.error(
                "Malformed Geoapify Places payload type=%s",
                type(exc).__name__,
            )
            raise _provider_error(502) from exc

        return tuple(
            ProviderPlace(
                provider_place_id=feature.properties.place_id,
                name=feature.properties.name,
                categories=tuple(feature.properties.categories),
                address=feature.properties.formatted
                or feature.properties.address_line1,
                longitude=feature.geometry.coordinates[0],
                latitude=feature.geometry.coordinates[1],
                distance_meters=feature.properties.distance,
            )
            for feature in collection.features
        )

    async def get_place_details(
        self, *, provider_place_id: str
    ) -> ProviderPlaceDetail | None:
        """Fetch one place by its Geoapify ``place_id``.

        Returns ``None`` when the provider says the identifier is invalid or the place is
        unavailable. An empty ``features`` list is treated the same way. Every other provider
        failure becomes an app error; provider messages and URLs are never returned.
        """
        try:
            response = await self._http.get(
                PLACE_DETAILS_PATH,
                params={"id": provider_place_id},
                headers={"x-api-key": self._place_details_api_key},
            )
        except httpx.TimeoutException as exc:
            logger.warning("Geoapify Place Details timed out")
            raise AppError(
                code="provider_timeout",
                message=DETAILS_PROVIDER_TIMEOUT_MESSAGE,
                status_code=504,
            ) from exc
        except httpx.HTTPError as exc:
            logger.warning(
                "Geoapify Place Details transport error type=%s",
                type(exc).__name__,
            )
            raise _provider_error(
                502,
                message=DETAILS_PROVIDER_ERROR_MESSAGE,
            ) from exc

        # Geoapify documents 400 (not 404) for an invalid/unavailable place identifier.
        if response.status_code in (400, 404):
            logger.info(
                "Geoapify Place Details unavailable status=%s",
                response.status_code,
            )
            return None

        if response.status_code != 200:
            logger.warning("Geoapify Place Details status=%s", response.status_code)
            raise _provider_error(
                response.status_code,
                message=DETAILS_PROVIDER_ERROR_MESSAGE,
            )

        try:
            collection = _DetailFeatureCollection.model_validate(response.json())
        except (ValueError, ValidationError) as exc:
            logger.error(
                "Malformed Geoapify Place Details payload type=%s",
                type(exc).__name__,
            )
            raise _provider_error(
                502,
                message=DETAILS_PROVIDER_ERROR_MESSAGE,
            ) from exc

        if not collection.features:
            return None

        properties = collection.features[0].properties
        if properties.lat is None or properties.lon is None:
            logger.error(
                "Malformed Geoapify Place Details payload: missing coordinates"
            )
            raise _provider_error(
                502,
                message=DETAILS_PROVIDER_ERROR_MESSAGE,
            )

        image = None
        media = properties.wiki_and_media
        if media is not None and media.image is not None:
            datasource = properties.datasource
            image = ProviderPlaceImage(
                url=media.image,
                source_reference=media.wikimedia_commons,
                attribution=datasource.attribution if datasource else None,
                source_url=datasource.url if datasource else None,
                license=datasource.license if datasource else None,
            )

        return ProviderPlaceDetail(
            provider_place_id=properties.place_id,
            name=properties.name,
            categories=tuple(properties.categories),
            address=properties.formatted or properties.address_line1,
            latitude=properties.lat,
            longitude=properties.lon,
            website=properties.website,
            opening_hours=properties.opening_hours,
            description=properties.description,
            image=image,
        )


def create_places_http_client() -> httpx.AsyncClient:
    """Build the shared outbound HTTP client with explicit connect/read timeouts."""
    return httpx.AsyncClient(
        base_url=GEOAPIFY_BASE_URL,
        timeout=httpx.Timeout(
            READ_TIMEOUT_SECONDS,
            connect=CONNECT_TIMEOUT_SECONDS,
        ),
    )
