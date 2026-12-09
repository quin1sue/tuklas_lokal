"""Conservative Wikimedia Commons image fallback for Place Details.

Commons search is not proof that a file depicts a specific establishment. This service accepts a
candidate only when the file title identifies the requested place and the candidate also has
Tagaytay context (in text or nearby geographic metadata). Descriptions can supply context, but a
non-descriptive title is not treated as identity on its own.

The check is deterministic text/location matching, not visual verification. A matching filename can
still be mislabelled or show a different part of a venue, so an accepted image is presented as a
Commons-sourced image with attribution, not as verified photographic evidence.
"""

import asyncio
import logging
import re
import time
import unicodedata
from collections import OrderedDict
from collections.abc import Callable
from dataclasses import dataclass
from typing import Protocol
from urllib.parse import urlsplit

from api.core.errors import AppError
from api.integrations.wikimedia import (
    WIKIMEDIA_IMAGE_MIME_TYPES,
    WIKIMEDIA_SEARCH_LIMIT,
    WikimediaImageCandidate,
    WikimediaSearchResult,
)
from api.schemas.place import PlaceImage
from api.utils.geo import haversine_distance_meters

logger = logging.getLogger(__name__)

POSITIVE_CACHE_TTL_SECONDS = 24 * 60 * 60
NEGATIVE_CACHE_TTL_SECONDS = 15 * 60
MAX_CACHE_ENTRIES = 128
MAX_IMAGE_URL_LENGTH = 2048
MAX_PLACE_NAME_LENGTH = 120
MAX_GEO_DISTANCE_METERS = 10_000.0
NEARBY_GEO_DISTANCE_METERS = 3_000.0
ALLOWED_IMAGE_HOSTS = frozenset(
    {"upload.wikimedia.org", "thumb.wikimedia.org"}
)
ALLOWED_FILE_PAGE_HOSTS = frozenset({"commons.wikimedia.org"})
GENERIC_NAME_TOKENS = frozenset(
    {
        "bar",
        "cafe",
        "city",
        "hotel",
        "inn",
        "park",
        "philippines",
        "resort",
        "restaurant",
        "resto",
        "shop",
        "store",
        "tagaytay",
    }
)
STOPWORDS = frozenset({"a", "an", "and", "at", "by", "in", "of", "on", "the", "to"})
TITLE_CONTEXT_TOKENS = frozenset(
    {
        "bar",
        "building",
        "cafe",
        "cavite",
        "city",
        "commons",
        "entrance",
        "exterior",
        "facade",
        "front",
        "garden",
        "grounds",
        "hotel",
        "image",
        "inn",
        "interior",
        "jpeg",
        "jpg",
        "park",
        "ph",
        "philippines",
        "photo",
        "pilipinas",
        "png",
        "resort",
        "restaurant",
        "shop",
        "sign",
        "signage",
        "store",
        "tagaytay",
        "view",
        "views",
        "wikimedia",
    }
)
CAMERA_FILE_PATTERN = re.compile(
    r"^(?:dsc|dscn|img|image|mvimg|pxl|sam)[-_\s]?\d+$", re.IGNORECASE
)
NEGATIVE_TITLE_TOKENS = frozenset(
    {"annex", "branch", "closed", "different", "former", "formerly", "old", "ruins"}
)


class WikimediaImageClient(Protocol):
    """The bounded provider capability the fallback needs."""

    async def search_files(
        self, *, query: str, limit: int = WIKIMEDIA_SEARCH_LIMIT
    ) -> tuple[WikimediaSearchResult, ...]: ...

    async def get_image_metadata(
        self, *, titles: tuple[str, ...]
    ) -> tuple[WikimediaImageCandidate, ...]: ...


@dataclass(frozen=True, slots=True)
class _CacheEntry:
    value: PlaceImage | None
    expires_at: float


def _normalize_text(value: str) -> str:
    normalized = unicodedata.normalize("NFKD", value.casefold())
    normalized = "".join(
        character for character in normalized if not unicodedata.combining(character)
    )
    normalized = re.sub(r"[^a-z0-9]+", " ", normalized)
    return " ".join(normalized.split())


def _tokens(value: str) -> set[str]:
    return {
        token
        for token in _normalize_text(value).split()
        if len(token) >= 2 and token not in STOPWORDS
    }


def _clean_place_name(value: str | None) -> str | None:
    if value is None:
        return None
    cleaned = " ".join(value.split()).strip()
    if not cleaned or len(cleaned) > MAX_PLACE_NAME_LENGTH:
        return None
    return cleaned


def _is_specific_place_name(value: str) -> bool:
    tokens = _tokens(value)
    if not tokens or not _normalize_text(value):
        return False
    return not tokens.issubset(GENERIC_NAME_TOKENS)


def _search_term(value: str) -> str:
    return " ".join(value.replace('"', " ").split()).strip()


def _file_title_text(value: str) -> str:
    title = value.strip()
    if title.casefold().startswith("file:"):
        title = title[5:]
    base, separator, extension = title.rpartition(".")
    if separator and 1 <= len(extension) <= 6:
        title = base
    return title


def _title_is_identity(value: str, place_name: str) -> bool:
    place_tokens = _tokens(place_name)
    title_tokens = _tokens(_file_title_text(value))
    if not place_tokens or not title_tokens:
        return False
    if not place_tokens.issubset(title_tokens):
        return False
    extras = {
        token
        for token in title_tokens - place_tokens - TITLE_CONTEXT_TOKENS
        if not (len(token) == 4 and token.isdigit())
    }
    if extras & NEGATIVE_TITLE_TOKENS:
        return False
    return not extras


def _title_is_neutral(value: str) -> bool:
    raw = _file_title_text(value).strip()
    if CAMERA_FILE_PATTERN.fullmatch(raw):
        return True
    tokens = _tokens(raw)
    return bool(tokens) and tokens.issubset(TITLE_CONTEXT_TOKENS)


def _has_exact_phrase(text: str, place_name: str) -> bool:
    phrase = _normalize_text(place_name)
    normalized = _normalize_text(text)
    return bool(phrase) and f" {phrase} " in f" {normalized} "


def _safe_https_url(
    value: str | None, *, allowed_hosts: frozenset[str]
) -> str | None:
    if value is None:
        return None
    candidate = value.strip()
    if not candidate or len(candidate) > MAX_IMAGE_URL_LENGTH:
        return None
    if any(character.isspace() for character in candidate):
        return None
    try:
        parsed = urlsplit(candidate)
        parsed.port
    except ValueError:
        return None
    if (
        parsed.scheme.casefold() != "https"
        or not parsed.hostname
        or parsed.username is not None
        or parsed.password is not None
        or parsed.hostname.casefold().rstrip(".") not in allowed_hosts
        or parsed.path in {"", "/"}
    ):
        return None
    return candidate


def _display_url(candidate: WikimediaImageCandidate) -> str | None:
    thumbnail = _safe_https_url(
        candidate.thumbnail_url, allowed_hosts=ALLOWED_IMAGE_HOSTS
    )
    if thumbnail is not None:
        return thumbnail
    return _safe_https_url(
        candidate.original_url, allowed_hosts=ALLOWED_IMAGE_HOSTS
    )


def _candidate_context(
    candidate: WikimediaImageCandidate,
    *,
    place_latitude: float,
    place_longitude: float,
) -> tuple[bool, float]:
    """Return whether location context is present, plus a small deterministic score."""
    text = " ".join(
        part for part in (candidate.title, candidate.description) if part is not None
    )
    mentions_tagaytay = "tagaytay" in _tokens(text)
    if candidate.latitude is None or candidate.longitude is None:
        return mentions_tagaytay, 0.0

    distance = haversine_distance_meters(
        latitude1=place_latitude,
        longitude1=place_longitude,
        latitude2=candidate.latitude,
        longitude2=candidate.longitude,
    )
    if distance > MAX_GEO_DISTANCE_METERS:
        return False, 0.0
    if distance <= NEARBY_GEO_DISTANCE_METERS:
        return True, 20.0
    return mentions_tagaytay, 5.0


def _candidate_score(
    candidate: WikimediaImageCandidate,
    *,
    place_name: str,
    place_latitude: float,
    place_longitude: float,
) -> int | None:
    description = candidate.description or ""
    place_tokens = _tokens(place_name)
    if (_tokens(description) - place_tokens) & NEGATIVE_TITLE_TOKENS:
        return None
    title_identity = _title_is_identity(candidate.title, place_name)
    description_identity = (
        _has_exact_phrase(description, place_name)
        and _title_is_neutral(candidate.title)
    )
    if not title_identity and not description_identity:
        return None

    has_context, geo_score = _candidate_context(
        candidate,
        place_latitude=place_latitude,
        place_longitude=place_longitude,
    )
    if not has_context:
        return None

    score = 100 if title_identity else 60
    if "tagaytay" in _tokens(candidate.title):
        score += 10
    if "tagaytay" in _tokens(description):
        score += 10
    score += int(geo_score)
    return score


def _acceptable_candidate(candidate: WikimediaImageCandidate) -> bool:
    if (candidate.mime_type or "").casefold() not in WIKIMEDIA_IMAGE_MIME_TYPES:
        return False
    if _display_url(candidate) is None:
        return False
    if _safe_https_url(
        candidate.file_page_url, allowed_hosts=ALLOWED_FILE_PAGE_HOSTS
    ) is None:
        return False
    if not candidate.creator or not candidate.license_name:
        return False
    # License URLs are not fetched and may live on any HTTPS host, so this check is
    # intentionally schema-only rather than an allow-list.
    return _is_safe_https_any_host(candidate.license_url)


def _is_safe_https_any_host(value: str | None) -> bool:
    if value is None:
        return False
    candidate = value.strip()
    if not candidate or len(candidate) > MAX_IMAGE_URL_LENGTH:
        return False
    if any(character.isspace() for character in candidate):
        return False
    try:
        parsed = urlsplit(candidate)
        parsed.port
    except ValueError:
        return False
    return (
        parsed.scheme.casefold() == "https"
        and bool(parsed.hostname)
        and parsed.username is None
        and parsed.password is None
        and parsed.path not in {"", "/"}
    )


def select_relevant_image(
    *,
    place_name: str,
    latitude: float,
    longitude: float,
    candidates: tuple[WikimediaImageCandidate, ...],
) -> WikimediaImageCandidate | None:
    """Select one candidate using only conservative text and location evidence."""
    if not _is_specific_place_name(place_name):
        return None

    ranked: list[tuple[int, str, WikimediaImageCandidate]] = []
    for candidate in candidates:
        if not _acceptable_candidate(candidate):
            continue
        score = _candidate_score(
            candidate,
            place_name=place_name,
            place_latitude=latitude,
            place_longitude=longitude,
        )
        if score is None:
            continue
        ranked.append((score, _normalize_text(candidate.title), candidate))

    if not ranked:
        return None
    ranked.sort(key=lambda item: (-item[0], item[1]))
    return ranked[0][2]


def _to_place_image(candidate: WikimediaImageCandidate) -> PlaceImage | None:
    image_url = _display_url(candidate)
    file_page_url = _safe_https_url(
        candidate.file_page_url, allowed_hosts=ALLOWED_FILE_PAGE_HOSTS
    )
    license_url = (
        candidate.license_url.strip()
        if _is_safe_https_any_host(candidate.license_url)
        else None
    )
    if image_url is None or file_page_url is None:
        return None
    return PlaceImage(
        url=image_url,
        provider="wikimedia_commons",
        attribution=candidate.creator,
        source_url=file_page_url,
        license_name=candidate.license_name,
        license_url=license_url,
    )


class WikimediaImageResolver:
    """Resolve one image per place with a bounded TTL cache and in-flight de-duplication."""

    def __init__(
        self,
        client: WikimediaImageClient,
        *,
        clock: Callable[[], float] = time.monotonic,
        positive_ttl_seconds: float = POSITIVE_CACHE_TTL_SECONDS,
        negative_ttl_seconds: float = NEGATIVE_CACHE_TTL_SECONDS,
        max_entries: int = MAX_CACHE_ENTRIES,
    ) -> None:
        self._client = client
        self._clock = clock
        self._positive_ttl = positive_ttl_seconds
        self._negative_ttl = negative_ttl_seconds
        self._max_entries = max(1, max_entries)
        self._cache: OrderedDict[str, _CacheEntry] = OrderedDict()
        self._inflight: dict[str, asyncio.Task[PlaceImage | None]] = {}

    def _cache_key(self, provider_place_id: str, place_name: str | None) -> str:
        return f"{provider_place_id}\0{_normalize_text(place_name or '')}"

    def _cached(self, key: str) -> tuple[bool, PlaceImage | None]:
        entry = self._cache.get(key)
        if entry is None:
            return False, None
        if self._clock() >= entry.expires_at:
            self._cache.pop(key, None)
            return False, None
        self._cache.move_to_end(key)
        return True, entry.value

    def _store(self, key: str, value: PlaceImage | None) -> None:
        ttl = self._positive_ttl if value is not None else self._negative_ttl
        self._cache[key] = _CacheEntry(
            value=value, expires_at=self._clock() + ttl
        )
        self._cache.move_to_end(key)
        while len(self._cache) > self._max_entries:
            self._cache.popitem(last=False)

    async def resolve(
        self,
        *,
        provider_place_id: str,
        place_name: str | None,
        latitude: float,
        longitude: float,
    ) -> PlaceImage | None:
        key = self._cache_key(provider_place_id, place_name)
        found, cached = self._cached(key)
        if found:
            return cached

        task = self._inflight.get(key)
        if task is None:
            task = asyncio.create_task(
                self._resolve_and_cache(
                    key=key,
                    place_name=place_name,
                    latitude=latitude,
                    longitude=longitude,
                )
            )
            self._inflight[key] = task
            task.add_done_callback(
                lambda completed, cache_key=key: self._finish(cache_key, completed)
            )
        return await asyncio.shield(task)

    def _finish(
        self, key: str, task: asyncio.Task[PlaceImage | None]
    ) -> None:
        if self._inflight.get(key) is task:
            self._inflight.pop(key, None)

    async def _resolve_and_cache(
        self,
        *,
        key: str,
        place_name: str | None,
        latitude: float,
        longitude: float,
    ) -> PlaceImage | None:
        try:
            image = await self._resolve_uncached(
                place_name=place_name,
                latitude=latitude,
                longitude=longitude,
            )
        except AppError as exc:
            logger.warning(
                "Wikimedia image fallback unavailable code=%s", exc.code
            )
            image = None
        except Exception as exc:  # Defensive: an image must never fail Details.
            logger.error(
                "Wikimedia image fallback failed type=%s", type(exc).__name__
            )
            image = None
        self._store(key, image)
        return image

    async def _resolve_uncached(
        self,
        *,
        place_name: str | None,
        latitude: float,
        longitude: float,
    ) -> PlaceImage | None:
        cleaned_name = _clean_place_name(place_name)
        if cleaned_name is None or not _is_specific_place_name(cleaned_name):
            return None

        query = f'"{_search_term(cleaned_name)}" Tagaytay City Philippines'
        hits = await self._client.search_files(
            query=query, limit=WIKIMEDIA_SEARCH_LIMIT
        )
        if not hits:
            logger.info("Wikimedia image search returned no candidates")
            return None

        candidates = await self._client.get_image_metadata(
            titles=tuple(hit.title for hit in hits)
        )
        selected = select_relevant_image(
            place_name=cleaned_name,
            latitude=latitude,
            longitude=longitude,
            candidates=candidates,
        )
        if selected is None:
            logger.info(
                "Wikimedia image search rejected all candidates candidates=%d",
                len(candidates),
            )
            return None

        image = _to_place_image(selected)
        logger.info(
            "Wikimedia image selected candidates=%d accepted=%s",
            len(candidates),
            image is not None,
        )
        return image
