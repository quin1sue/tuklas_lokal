"""AI identification orchestration and deterministic candidate matching.

The pipeline deliberately separates three kinds of evidence:

1. Gemini supplies *clues* extracted from the image.
2. Geoapify supplies the place records and coordinates.
3. This service decides which candidates are usable and returns an app-owned outcome.

Ranking is intentionally simple and transparent: normalized name matching first, then token overlap
with visible text/keywords and the provider address, then place-type/category consistency. There are
no embeddings, model-based reranking, confidence percentages, or invented place facts.
"""

import logging
import re
import unicodedata
from dataclasses import dataclass
from api.content.loader import Boundary
from api.schemas.identify import (
    IdentifyMatch,
    IdentifyOutcome,
    IdentifyResponse,
    ImageClues,
    PlaceType,
)
from api.schemas.place import AppCategory, PlaceSummary
from api.services.places import PLACE_ATTRIBUTION, PlacesSearchClient, search_places

logger = logging.getLogger(__name__)

IDENTIFY_SEARCH_LIMIT = 10
MAX_MATCHES = 5
STRONG_MATCH_SCORE = 80
STRONG_MATCH_MARGIN = 15

PLACE_TYPE_CATEGORY: dict[PlaceType, AppCategory] = {
    PlaceType.CAFE: AppCategory.CAFES,
    PlaceType.RESTAURANT: AppCategory.FOOD,
    PlaceType.ATTRACTION: AppCategory.ATTRACTIONS,
    PlaceType.SCENIC_SPOT: AppCategory.SCENIC_SPOTS,
    PlaceType.NATURE: AppCategory.NATURE,
    PlaceType.SHOPPING: AppCategory.SHOPPING,
}

GENERIC_NAMES = {
    "bar",
    "cafe",
    "hotel",
    "inn",
    "park",
    "restaurant",
    "resort",
    "resto",
    "shop",
    "store",
}
STOPWORDS = {"a", "an", "and", "at", "by", "in", "of", "on", "the", "to"}


@dataclass(frozen=True, slots=True)
class SearchQuery:
    """One bounded provider query derived from the clues."""

    name: str | None
    category: AppCategory | None


@dataclass(frozen=True, slots=True)
class RankedCandidate:
    """Internal ranking result; the numeric score is never exposed."""

    place: PlaceSummary
    score: int
    reasons: tuple[str, ...]
    strong_name: bool


def _clean_text(value: str | None) -> str | None:
    if value is None:
        return None
    text = " ".join(value.split()).strip()
    if not text or text.casefold() in {"n/a", "none", "null", "unknown"}:
        return None
    return text


def _clean_items(values: list[str]) -> list[str]:
    cleaned: list[str] = []
    seen: set[str] = set()
    for value in values:
        text = _clean_text(value)
        if text is None:
            continue
        key = text.casefold()
        if key in seen:
            continue
        seen.add(key)
        cleaned.append(text)
    return cleaned


def normalize_clues(clues: ImageClues) -> ImageClues:
    """Strip empty/duplicate model output before using it as search evidence."""
    return ImageClues(
        visible_name=_clean_text(clues.visible_name),
        visible_text=_clean_items(clues.visible_text),
        place_type=clues.place_type,
        visual_clues=_clean_items(clues.visual_clues),
        landmark_clues=_clean_items(clues.landmark_clues),
        search_keywords=_clean_items(clues.search_keywords),
    )


def clue_category(clues: ImageClues) -> AppCategory | None:
    """Map only the small supported place-type vocabulary to an app category."""
    return PLACE_TYPE_CATEGORY.get(clues.place_type)


def _supplementary_terms(clues: ImageClues) -> list[str]:
    terms = [*clues.search_keywords, *clues.visible_text]
    cleaned: list[str] = []
    seen: set[str] = set()
    for term in terms:
        text = _clean_text(term)
        if text is None or len(text) > 80:
            continue
        key = text.casefold()
        if key in seen:
            continue
        seen.add(key)
        cleaned.append(text)
    return cleaned


def build_search_queries(clues: ImageClues) -> tuple[SearchQuery, ...]:
    """Build at most two queries without submitting every AI keyword to Geoapify."""
    category = clue_category(clues)
    name = clues.visible_name
    queries: list[SearchQuery] = []

    if name is not None:
        queries.append(SearchQuery(name=name, category=None))
    elif category is not None:
        queries.append(SearchQuery(name=None, category=category))

    supplementary = _supplementary_terms(clues)
    for term in supplementary:
        if name is not None and term.casefold() == name.casefold():
            continue
        query = SearchQuery(name=term, category=None)
        if query not in queries:
            queries.append(query)
            break

    return tuple(queries[:2])


def has_usable_evidence(clues: ImageClues) -> bool:
    return bool(
        clues.visible_name
        or clues.visible_text
        or clues.search_keywords
        or clue_category(clues) is not None
    )


def _normalize_name(value: str) -> str:
    normalized = unicodedata.normalize("NFKD", value.casefold())
    normalized = "".join(char for char in normalized if not unicodedata.combining(char))
    normalized = re.sub(r"[^a-z0-9]+", " ", normalized)
    return " ".join(normalized.split())


def _tokens(value: str) -> set[str]:
    return {
        token
        for token in _normalize_name(value).split()
        if len(token) >= 2 and token not in STOPWORDS
    }


def _is_generic_name(value: str) -> bool:
    tokens = _tokens(value)
    return not tokens or all(token in GENERIC_NAMES for token in tokens)


def _name_signal(
    visible_name: str | None, provider_name: str
) -> tuple[int, tuple[str, ...], bool]:
    visible = _normalize_name(visible_name) if visible_name else ""
    provider = _normalize_name(provider_name)
    if not visible or not provider:
        return 0, (), False

    strong_name = not _is_generic_name(visible)
    if visible == provider:
        return (
            (100 if strong_name else 40),
            ("Visible name exactly matches the provider place name.",),
            strong_name,
        )

    if (
        len(visible) >= 5
        and (visible in provider or provider in visible)
        and (len(visible.split()) >= 2 or len(visible) >= 8)
    ):
        return (
            (70 if strong_name else 25),
            ("Visible name closely matches the provider place name.",),
            strong_name,
        )

    visible_tokens = _tokens(visible_name or "")
    provider_tokens = _tokens(provider_name)
    if not visible_tokens or not provider_tokens:
        return 0, (), False
    overlap = visible_tokens & provider_tokens
    if len(overlap) < 2:
        return 0, (), False
    coverage = len(overlap) / len(visible_tokens)
    if coverage >= 0.75:
        return 45, ("Visible-name words overlap the provider place name.",), strong_name
    if coverage >= 0.5:
        return 30, ("Some visible-name words overlap the provider place name.",), False
    return 10, (), False


def rank_candidates(
    *,
    clues: ImageClues,
    places: tuple[PlaceSummary, ...],
) -> tuple[RankedCandidate, ...]:
    """Rank normalized provider places with deterministic, explainable signals."""
    clue_tokens: set[str] = set()
    if clues.visible_name:
        clue_tokens |= _tokens(clues.visible_name)
    for item in (
        *clues.visible_text,
        *clues.search_keywords,
        *clues.landmark_clues,
    ):
        clue_tokens |= _tokens(item)
    category = clue_category(clues)

    ranked: list[RankedCandidate] = []
    for place in places:
        provider_name = place.name
        address = place.address or ""
        score, reasons, strong_name = _name_signal(
            clues.visible_name, provider_name
        )
        reason_list = list(reasons)

        provider_tokens = _tokens(provider_name) | _tokens(address)
        shared = clue_tokens & provider_tokens
        if shared:
            score += min(20, 4 * len(shared))
            reason_list.append(
                "Visible text or keywords overlap the provider listing."
            )

        place_category = place.app_category
        if category is not None and place_category == category:
            score += 15
            reason_list.append(
                "The visible place type is consistent with the provider category."
            )

        if not reason_list:
            reason_list.append("Found from the extracted search clue.")

        ranked.append(
            RankedCandidate(
                place=place,
                score=score,
                reasons=tuple(dict.fromkeys(reason_list)),
                strong_name=strong_name,
            )
        )

    ranked.sort(
        key=lambda candidate: (
            -candidate.score,
            candidate.place.provider_place_id,
        )
    )
    return tuple(ranked)


def choose_outcome(
    ranked: tuple[RankedCandidate, ...],
) -> tuple[IdentifyOutcome, tuple[RankedCandidate, ...]]:
    """Turn ranking into an honest result without exposing an internal score."""
    if not ranked:
        return IdentifyOutcome.NO_MATCHES, ()

    top = ranked[0]
    margin = top.score - (ranked[1].score if len(ranked) > 1 else 0)
    if (
        top.strong_name
        and top.score >= STRONG_MATCH_SCORE
        and margin >= STRONG_MATCH_MARGIN
    ):
        return IdentifyOutcome.MATCHED, (top,)

    return IdentifyOutcome.POSSIBLE_MATCHES, ranked[:MAX_MATCHES]


def _deduplicate(places: list[PlaceSummary]) -> tuple[PlaceSummary, ...]:
    seen: set[str] = set()
    unique: list[PlaceSummary] = []
    for place in places:
        provider_id = place.provider_place_id
        if provider_id in seen:
            continue
        seen.add(provider_id)
        unique.append(place)
    return tuple(unique)


async def identify_places(
    *,
    clues: ImageClues,
    client: PlacesSearchClient,
    boundary: Boundary,
) -> IdentifyResponse:
    """Run bounded searches, deduplicate, rank, and build the public response."""
    clues = normalize_clues(clues)
    if not has_usable_evidence(clues):
        return IdentifyResponse(
            outcome=IdentifyOutcome.INSUFFICIENT_EVIDENCE,
            matches=[],
            area=boundary.name,
            attribution=list(PLACE_ATTRIBUTION),
        )

    candidates: list[PlaceSummary] = []
    for query in build_search_queries(clues):
        places = await search_places(
            client=client,
            boundary=boundary,
            name=query.name,
            category=query.category,
            latitude=None,
            longitude=None,
            limit=IDENTIFY_SEARCH_LIMIT,
        )
        candidates.extend(places)

    ranked = rank_candidates(clues=clues, places=_deduplicate(candidates))
    outcome, selected = choose_outcome(ranked)
    logger.info(
        "Identify completed outcome=%s candidates=%d", outcome.value, len(ranked)
    )
    return IdentifyResponse(
        outcome=outcome,
        matches=[
            IdentifyMatch(place=candidate.place, match_reasons=list(candidate.reasons))
            for candidate in selected
        ],
        area=boundary.name,
        attribution=list(PLACE_ATTRIBUTION),
    )
