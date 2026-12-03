"""App-owned contracts for AI place identification.

Gemini output is deliberately modelled as *clues*, not place facts. The public response contains only
provider-backed place summaries plus deterministic match reasons. No model confidence or free-form
model explanation is exposed.
"""

from enum import StrEnum

from pydantic import BaseModel, Field

from api.schemas.place import PlaceSummary

MAX_CLUE_ITEMS = 8
MAX_CLUE_TEXT_LENGTH = 120


class PlaceType(StrEnum):
    """The small, useful place-type vocabulary requested from Gemini."""

    CAFE = "cafe"
    RESTAURANT = "restaurant"
    ATTRACTION = "attraction"
    SCENIC_SPOT = "scenic_spot"
    NATURE = "nature"
    SHOPPING = "shopping"
    HOTEL = "hotel"
    UNKNOWN = "unknown"


class ImageClues(BaseModel):
    """Validated, untrusted image clues.

    This is the schema sent to Gemini as structured output and re-validated by us. It intentionally
    has no address, coordinates, opening hours, ratings, or provider identifiers: those must come
    from Geoapify.
    """

    visible_name: str | None = Field(
        default=None,
        max_length=MAX_CLUE_TEXT_LENGTH,
        description="A business or place name clearly readable in the image; null when uncertain.",
    )
    visible_text: list[str] = Field(
        default_factory=list,
        max_length=MAX_CLUE_ITEMS,
        description="Short pieces of readable signage or text relevant to identifying the place.",
    )
    place_type: PlaceType = Field(
        default=PlaceType.UNKNOWN,
        description="General visible place type, or unknown when uncertain.",
    )
    visual_clues: list[str] = Field(
        default_factory=list,
        max_length=MAX_CLUE_ITEMS,
        description="Distinctive visible features, such as a sign colour or building style.",
    )
    landmark_clues: list[str] = Field(
        default_factory=list,
        max_length=MAX_CLUE_ITEMS,
        description="Recognizable landmarks visible in or near the image, when supported.",
    )
    search_keywords: list[str] = Field(
        default_factory=list,
        max_length=MAX_CLUE_ITEMS,
        description="A few short search terms supported by visible evidence.",
    )


class IdentifyOutcome(StrEnum):
    """Honest result categories; there is no confidence percentage."""

    MATCHED = "matched"
    POSSIBLE_MATCHES = "possible_matches"
    INSUFFICIENT_EVIDENCE = "insufficient_evidence"
    NO_MATCHES = "no_matches"


class IdentifyMatch(BaseModel):
    """One provider-backed candidate and deterministic reasons for its inclusion."""

    place: PlaceSummary
    match_reasons: list[str] = Field(
        default_factory=list,
        description="Deterministic, human-readable evidence. Never a probability or model text.",
    )


class IdentifyResponse(BaseModel):
    """Identification result plus the attribution the client must display."""

    outcome: IdentifyOutcome
    matches: list[IdentifyMatch] = Field(
        default_factory=list,
        description="Provider-backed candidates. Empty for insufficient evidence or no matches.",
    )
    area: str = Field(
        description="Supported area that candidate places were checked against.",
        examples=["Tagaytay City"],
    )
    attribution: list[str] = Field(
        description="Credits required when displaying candidate places.",
        examples=[["© OpenStreetMap contributors", "Powered by Geoapify"]],
    )
