"""App-owned place contracts.

Geoapify category keys are provider data and stay behind the integration/service boundary. The
client sees only this enum, which mirrors the MVP's initial category list.
"""

from enum import StrEnum
from typing import Literal

from pydantic import BaseModel, Field


class AppCategory(StrEnum):
    """Product categories exposed by the API.

    Provisional: the full taxonomy is still pending (``docs/DECISIONS.md``). These eight values are
    the MVP's initial candidate list.
    """

    FOOD = "food"
    CAFES = "cafes"
    NATURE = "nature"
    SCENIC_SPOTS = "scenic_spots"
    SHOPPING = "shopping"
    ATTRACTIONS = "attractions"
    STUDY_SPOTS = "study_spots"
    HANGOUT = "hangout"


class PlaceSummary(BaseModel):
    """A normalized search result. No raw Geoapify payload is exposed."""

    provider_place_id: str = Field(
        description="Opaque Geoapify place id, used later for Place Details.",
        examples=["512a2c0a3f6a4b1f4059a8f0e5b3d2c1"],
    )
    name: str = Field(
        description="Display name. Falls back to the address when the provider has no name.",
        examples=["Olivarez Plaza"],
    )
    app_category: AppCategory | None = Field(
        default=None,
        description="App-owned category derived from the provider's category keys. Null when no "
        "mapped category applies.",
    )
    address: str | None = Field(
        default=None,
        description="Provider display address, when available.",
        examples=["Tagaytay - Nasugbu Hwy, Tagaytay, 4120 Cavite, Philippines"],
    )
    latitude: float = Field(description="WGS84 latitude.", examples=[14.1175347])
    longitude: float = Field(description="WGS84 longitude.", examples=[120.9619564])
    distance_meters: float | None = Field(
        default=None,
        description="Straight-line distance from the supplied origin in meters. Present when the "
        "request included an origin; nearby discovery always computes it locally.",
    )


class NearbyPlace(PlaceSummary):
    """A nearby result whose distance is always calculated from the request origin."""

    distance_meters: float = Field(
        description="Straight-line distance from the request origin in meters.",
        examples=[842.3],
    )


class PlaceImage(BaseModel):
    """One optional representative image supplied with a place.

    The image may come from Geoapify's place metadata or the Wikimedia Commons fallback. ``url``
    and every optional URL have already passed HTTPS validation in the service; no image is
    downloaded or proxied by the backend. A Commons image is still text-matched metadata, not
    visual verification of the photograph.
    """

    url: str = Field(
        description="HTTPS image URL suitable for display.",
        examples=["https://upload.wikimedia.org/wikipedia/commons/example.jpg"],
    )
    provider: Literal["geoapify", "wikimedia_commons"] | None = Field(
        default=None,
        description="Where the normalized image metadata came from. Null for older responses that "
        "predate source tagging.",
    )
    attribution: str | None = Field(
        default=None,
        description="Creator/source credit supplied by the image provider. A Geoapify image may "
        "carry only place-data attribution; that must not be described as the photo's license.",
    )
    source_url: str | None = Field(
        default=None,
        description="HTTPS Commons file page for a Wikimedia image, or the provider-supplied "
        "source/copyright URL for a Geoapify image.",
    )
    license_name: str | None = Field(
        default=None,
        description="Image-specific license name. Absent when the provider does not supply one; "
        "never inferred from the OSM database license.",
    )
    license_url: str | None = Field(
        default=None,
        description="HTTPS image-specific license URL when the provider supplies one.",
    )


class PlaceDetail(BaseModel):
    """Normalized details for one place.

    Only fields Geoapify's documented ``details`` feature can supply are exposed. Ratings, review
    counts, price level, photo galleries, and unenumerated contact/facility sub-fields are
    intentionally absent rather than fabricated. At most one optional provider image is exposed.
    Optional values stay ``null`` when the provider has no data.
    """

    provider_place_id: str = Field(
        description="Opaque Geoapify place id from the search result.",
        examples=["512a2c0a3f6a4b1f4059a8f0e5b3d2c1"],
    )
    name: str = Field(
        description="Display name. Falls back to the provider address when no name is tagged.",
        examples=["Olivarez Plaza"],
    )
    app_category: AppCategory | None = Field(
        default=None,
        description="App-owned category derived from the provider's category keys.",
    )
    address: str | None = Field(
        default=None,
        description="Provider display address, when available.",
        examples=["Tagaytay - Nasugbu Hwy, Tagaytay, 4120 Cavite, Philippines"],
    )
    latitude: float = Field(description="WGS84 latitude.", examples=[14.1175347])
    longitude: float = Field(description="WGS84 longitude.", examples=[120.9619564])
    website: str | None = Field(
        default=None,
        description="Provider-supplied website URL. Not validated or rewritten by the app.",
        examples=["https://example.com/olivarez-plaza"],
    )
    opening_hours: str | None = Field(
        default=None,
        description="Provider-supplied opening-hours text. Format is not normalized and may be "
        "absent even for a place that has hours.",
        examples=["Mo-Su 10:00-21:00"],
    )
    description: str | None = Field(
        default=None,
        description="Provider-supplied description, when available.",
    )
    image: PlaceImage | None = Field(
        default=None,
        description="Optional single provider-supplied image. Missing or unsafe image metadata is "
        "omitted; it never fails the place response.",
    )


class PlaceDetailResponse(BaseModel):
    """One normalized place plus the attribution the client must display."""

    place: PlaceDetail
    area: str = Field(
        description="Supported area that was checked before returning the place.",
        examples=["Tagaytay City"],
    )
    attribution: list[str] = Field(
        description="Credits required when displaying this place.",
        examples=[["© OpenStreetMap contributors", "Powered by Geoapify"]],
    )


class PlaceSearchResponse(BaseModel):
    """Search results plus the attribution the client must display."""

    places: list[PlaceSummary] = Field(
        description="Places inside the supported area, in provider ranking order."
    )
    count: int = Field(description="Number of returned places.", examples=[2])
    area: str = Field(
        description="Supported area the search was bounded to.",
        examples=["Tagaytay City"],
    )
    attribution: list[str] = Field(
        description="Credits required when displaying these results.",
        examples=[["© OpenStreetMap contributors", "Powered by Geoapify"]],
    )


class NearbyResponse(BaseModel):
    """Nearby results, nearest first, plus the attribution the client must display."""

    places: list[NearbyPlace] = Field(
        description="Places inside the supported area and requested radius, nearest first."
    )
    count: int = Field(description="Number of returned places.", examples=[2])
    area: str = Field(
        description="Supported area the discovery request was bounded to.",
        examples=["Tagaytay City"],
    )
    attribution: list[str] = Field(
        description="Credits required when displaying these results.",
        examples=[["© OpenStreetMap contributors", "Powered by Geoapify"]],
    )
