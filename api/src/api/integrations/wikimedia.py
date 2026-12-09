"""Wikimedia Commons MediaWiki API client.

The client owns only provider URL construction, request/response parsing, and provider error
translation. It does not decide whether a file depicts the requested place: that conservative
text-and-location check lives in ``services/wikimedia_images.py``.

Verified against the official MediaWiki Action API documentation on 2026-12-09:

- ``list=search`` performs a full-text search and accepts ``srnamespace`` and ``srlimit``.
- ``prop=imageinfo`` accepts ``titles``, ``iiprop``, ``iiurlwidth``, and ``iiextmetadatafilter``.
- ``extmetadata`` values are HTML-formatted and optional; CommonsMetadata documents
  ``ImageDescription``, ``Artist``, ``Attribution``, ``LicenseShortName``, ``LicenseUrl``, and
  ``GPSLatitude``/``GPSLongitude``.
- Wikimedia requires a descriptive User-Agent and requests that read calls are made in series.
- The documented ``descriptionurl`` is the Commons file-description page.

No credential is used. Requests are GETs with no retries, and logs contain neither the search text
nor request headers.
"""

import logging
from dataclasses import dataclass
from html.parser import HTMLParser
from urllib.parse import urlsplit

import httpx
from pydantic import BaseModel, Field, ValidationError

from api import __version__
from api.core.errors import AppError

logger = logging.getLogger(__name__)

WIKIMEDIA_SEARCH_LIMIT = 5
WIKIMEDIA_THUMBNAIL_WIDTH = 800
WIKIMEDIA_CONNECT_TIMEOUT_SECONDS = 5.0
WIKIMEDIA_READ_TIMEOUT_SECONDS = 10.0
WIKIMEDIA_USER_AGENT = (
    f"TuklasLokal/{__version__} "
    "(educational class project; backend-only; no public deployment)"
)
WIKIMEDIA_IMAGE_MIME_TYPES = frozenset(
    {"image/jpeg", "image/png", "image/webp"}
)
EXTMETADATA_KEYS = (
    "ImageDescription",
    "Artist",
    "Attribution",
    "LicenseShortName",
    "LicenseUrl",
    "GPSLatitude",
    "GPSLongitude",
)

WIKIMEDIA_PROVIDER_ERROR_MESSAGE = (
    "The image source is temporarily unavailable."
)
WIKIMEDIA_TIMEOUT_MESSAGE = "The image source took too long to respond."
WIKIMEDIA_RATE_LIMIT_MESSAGE = (
    "The image source has reached its request limit."
)


@dataclass(frozen=True, slots=True)
class WikimediaSearchResult:
    """One file-namespace search hit. Search rank is retained only for deterministic collection."""

    title: str


@dataclass(frozen=True, slots=True)
class WikimediaImageCandidate:
    """Provider metadata reduced to fields the relevance service can evaluate."""

    title: str
    description: str | None
    creator: str | None
    license_name: str | None
    license_url: str | None
    file_page_url: str | None
    original_url: str | None
    thumbnail_url: str | None
    mime_type: str | None
    latitude: float | None
    longitude: float | None


class _SearchHit(BaseModel):
    title: str = Field(min_length=1)


class _SearchQuery(BaseModel):
    search: list[_SearchHit] = Field(default_factory=list)


class _ApiError(BaseModel):
    code: str = ""


class _SearchEnvelope(BaseModel):
    query: _SearchQuery | None = None
    error: _ApiError | None = None


class _ImageInfo(BaseModel):
    url: str | None = None
    descriptionurl: str | None = None
    thumburl: str | None = None
    mime: str | None = None
    extmetadata: dict[str, object] = Field(default_factory=dict)


class _ImagePage(BaseModel):
    title: str = Field(min_length=1)
    imageinfo: list[_ImageInfo] = Field(default_factory=list)


class _PagesQuery(BaseModel):
    pages: dict[str, _ImagePage] = Field(default_factory=dict)


class _MetadataEnvelope(BaseModel):
    query: _PagesQuery | None = None
    error: _ApiError | None = None


class _TextExtractor(HTMLParser):
    """Extract visible text from CommonsMetadata's documented HTML-formatted values."""

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self._parts: list[str] = []
        self._ignored_depth = 0

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        if tag.casefold() in {"script", "style"}:
            self._ignored_depth += 1

    def handle_endtag(self, tag: str) -> None:
        if tag.casefold() in {"script", "style"} and self._ignored_depth:
            self._ignored_depth -= 1

    def handle_data(self, data: str) -> None:
        if not self._ignored_depth:
            self._parts.append(data)

    def text(self) -> str:
        return " ".join("".join(self._parts).split())


def _html_to_text(value: object, *, max_length: int = 1000) -> str | None:
    if not isinstance(value, str):
        return None
    parser = _TextExtractor()
    try:
        parser.feed(value)
        parser.close()
    except (ValueError, AssertionError):
        return None
    text = parser.text()
    return text[:max_length] if text else None


def _metadata_entry(extmetadata: dict[str, object], key: str) -> object | None:
    entry = extmetadata.get(key)
    if isinstance(entry, dict):
        return entry.get("value")
    return entry


def _metadata_text(
    extmetadata: dict[str, object], key: str, *, max_length: int = 1000
) -> str | None:
    return _html_to_text(_metadata_entry(extmetadata, key), max_length=max_length)


def _metadata_float(extmetadata: dict[str, object], key: str) -> float | None:
    value = _metadata_entry(extmetadata, key)
    if not isinstance(value, (str, int, float)):
        return None
    try:
        return float(value)
    except (TypeError, ValueError):
        return None


def _valid_api_url(value: str) -> str:
    """Reject an unsafe configured endpoint without inventing a replacement."""
    candidate = value.strip()
    if not candidate:
        raise ValueError("WIKIMEDIA_COMMONS_API must not be empty.")
    try:
        parsed = urlsplit(candidate)
        parsed.port
    except ValueError as exc:
        raise ValueError("WIKIMEDIA_COMMONS_API is not a valid URL.") from exc
    if (
        parsed.scheme.casefold() != "https"
        or not parsed.hostname
        or parsed.username is not None
        or parsed.password is not None
    ):
        raise ValueError("WIKIMEDIA_COMMONS_API must be an HTTPS URL without credentials.")
    return candidate


def _provider_error(message: str = WIKIMEDIA_PROVIDER_ERROR_MESSAGE) -> AppError:
    return AppError(code="provider_error", message=message, status_code=502)


def _rate_limited() -> AppError:
    return AppError(
        code="quota_exceeded",
        message=WIKIMEDIA_RATE_LIMIT_MESSAGE,
        status_code=429,
    )


def _raise_for_api_error(error: _ApiError | None) -> None:
    if error is None:
        return
    if error.code.casefold() in {"ratelimited", "maxlag"}:
        raise _rate_limited()
    raise _provider_error()


class WikimediaCommonsClient:
    """Async MediaWiki client for file search and image metadata."""

    def __init__(self, api_url: str, http: httpx.AsyncClient) -> None:
        self._api_url = _valid_api_url(api_url)
        self._http = http

    @property
    def _headers(self) -> dict[str, str]:
        return {
            "User-Agent": WIKIMEDIA_USER_AGENT,
            "Accept": "application/json",
        }

    async def _get(self, params: dict[str, object]) -> dict[str, object]:
        try:
            response = await self._http.get(
                self._api_url,
                params=params,
                headers=self._headers,
                timeout=httpx.Timeout(
                    WIKIMEDIA_READ_TIMEOUT_SECONDS,
                    connect=WIKIMEDIA_CONNECT_TIMEOUT_SECONDS,
                ),
            )
        except httpx.TimeoutException as exc:
            logger.warning("Wikimedia Commons request timed out")
            raise AppError(
                code="provider_timeout",
                message=WIKIMEDIA_TIMEOUT_MESSAGE,
                status_code=504,
            ) from exc
        except httpx.HTTPError as exc:
            logger.warning(
                "Wikimedia Commons transport error type=%s", type(exc).__name__
            )
            raise _provider_error() from exc

        if response.status_code == 429:
            logger.warning("Wikimedia Commons rate limited status=429")
            raise _rate_limited()
        if response.status_code != 200:
            logger.warning(
                "Wikimedia Commons request status=%s", response.status_code
            )
            raise _provider_error()

        try:
            payload = response.json()
        except ValueError as exc:
            logger.error("Malformed Wikimedia Commons JSON")
            raise _provider_error() from exc
        if not isinstance(payload, dict):
            logger.error("Malformed Wikimedia Commons payload type=not-an-object")
            raise _provider_error()
        return payload

    async def search_files(
        self, *, query: str, limit: int = WIKIMEDIA_SEARCH_LIMIT
    ) -> tuple[WikimediaSearchResult, ...]:
        """Search only the File namespace, capped at the small MVP limit."""
        cleaned_query = " ".join(query.split())
        if not cleaned_query:
            return ()
        bounded_limit = max(1, min(limit, WIKIMEDIA_SEARCH_LIMIT))
        payload = await self._get(
            {
                "action": "query",
                "list": "search",
                "srnamespace": 6,
                "srsearch": cleaned_query,
                "srlimit": bounded_limit,
                "format": "json",
            }
        )
        try:
            envelope = _SearchEnvelope.model_validate(payload)
        except ValidationError as exc:
            logger.error(
                "Malformed Wikimedia Commons search payload type=%s",
                type(exc).__name__,
            )
            raise _provider_error() from exc

        _raise_for_api_error(envelope.error)
        if envelope.query is None:
            logger.error("Malformed Wikimedia Commons search payload: missing query")
            raise _provider_error()

        seen: set[str] = set()
        results: list[WikimediaSearchResult] = []
        for hit in envelope.query.search:
            title = hit.title.strip()
            if not title or title in seen:
                continue
            if "|" in title or "\n" in title or "\r" in title:
                continue
            seen.add(title)
            results.append(WikimediaSearchResult(title=title))
        return tuple(results)

    async def get_image_metadata(
        self, *, titles: tuple[str, ...]
    ) -> tuple[WikimediaImageCandidate, ...]:
        """Fetch bounded metadata for search results in one request."""
        safe_titles: list[str] = []
        seen: set[str] = set()
        for title in titles[:WIKIMEDIA_SEARCH_LIMIT]:
            cleaned = title.strip()
            if (
                not cleaned
                or cleaned in seen
                or "|" in cleaned
                or "\n" in cleaned
                or "\r" in cleaned
            ):
                continue
            seen.add(cleaned)
            safe_titles.append(cleaned)
        if not safe_titles:
            return ()

        payload = await self._get(
            {
                "action": "query",
                "prop": "imageinfo",
                "titles": "|".join(safe_titles),
                "iiprop": "url|mime|size|extmetadata",
                "iiurlwidth": WIKIMEDIA_THUMBNAIL_WIDTH,
                "iiextmetadatafilter": "|".join(EXTMETADATA_KEYS),
                "format": "json",
            }
        )
        try:
            envelope = _MetadataEnvelope.model_validate(payload)
        except ValidationError as exc:
            logger.error(
                "Malformed Wikimedia Commons imageinfo payload type=%s",
                type(exc).__name__,
            )
            raise _provider_error() from exc

        _raise_for_api_error(envelope.error)
        if envelope.query is None:
            logger.error("Malformed Wikimedia Commons imageinfo payload: missing query")
            raise _provider_error()

        candidates: list[WikimediaImageCandidate] = []
        for page in envelope.query.pages.values():
            if not page.imageinfo:
                continue
            info = page.imageinfo[0]
            latitude = _metadata_float(info.extmetadata, "GPSLatitude")
            longitude = _metadata_float(info.extmetadata, "GPSLongitude")
            if not (
                latitude is not None
                and longitude is not None
                and -90.0 <= latitude <= 90.0
                and -180.0 <= longitude <= 180.0
            ):
                latitude = None
                longitude = None
            candidates.append(
                WikimediaImageCandidate(
                    title=page.title,
                    description=_metadata_text(info.extmetadata, "ImageDescription"),
                    creator=(
                        _metadata_text(info.extmetadata, "Artist", max_length=500)
                        or _metadata_text(
                            info.extmetadata, "Attribution", max_length=500
                        )
                    ),
                    license_name=_metadata_text(
                        info.extmetadata, "LicenseShortName", max_length=200
                    ),
                    license_url=_metadata_text(
                        info.extmetadata, "LicenseUrl", max_length=2048
                    ),
                    file_page_url=info.descriptionurl,
                    original_url=info.url,
                    thumbnail_url=info.thumburl,
                    mime_type=info.mime,
                    latitude=latitude,
                    longitude=longitude,
                )
            )
        return tuple(candidates)
