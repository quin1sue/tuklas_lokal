"""Deterministic tests for Commons relevance and the Place Details image fallback cache."""

import asyncio
from dataclasses import replace
from typing import Any

import pytest

from api.core.errors import AppError
from api.integrations.wikimedia import (
    WikimediaImageCandidate,
    WikimediaSearchResult,
)
from api.services.wikimedia_images import (
    WikimediaImageResolver,
    select_relevant_image,
)

PLACE_NAME = "Balay Dako"
PLACE_LATITUDE = 14.1175
PLACE_LONGITUDE = 120.9620
TAGAYTAY_TITLE = "File:Balay Dako, Tagaytay.jpg"
THUMB_URL = (
    "https://thumb.wikimedia.org/wikipedia/commons/thumb/"
    "balay-dako.jpg/800px-balay-dako.jpg"
)
ORIGINAL_URL = (
    "https://upload.wikimedia.org/wikipedia/commons/balay-dako.jpg"
)
HTTP_THUMB_URL = (
    "http://thumb.wikimedia.org/wikipedia/commons/thumb/"
    "balay-dako.jpg/800px-balay-dako.jpg"
)
LOOKALIKE_THUMB_URL = (
    "https://thumb.wikimedia.org.evil.test/wikipedia/commons/thumb/"
    "balay-dako.jpg/800px-balay-dako.jpg"
)
CREDENTIAL_THUMB_URL = (
    "https://user:secret@thumb.wikimedia.org/wikipedia/commons/thumb/"
    "balay-dako.jpg/800px-balay-dako.jpg"
)
FILE_PAGE_URL = (
    "https://commons.wikimedia.org/wiki/File:Balay_Dako,_Tagaytay.jpg"
)
LICENSE_URL = "https://creativecommons.org/licenses/by-sa/4.0/"


def _candidate(
    *,
    title: str = TAGAYTAY_TITLE,
    description: str | None = "Balay Dako restaurant in Tagaytay City.",
    creator: str | None = "Jane Doe",
    license_name: str | None = "CC BY-SA 4.0",
    license_url: str | None = LICENSE_URL,
    file_page_url: str | None = FILE_PAGE_URL,
    original_url: str | None = ORIGINAL_URL,
    thumbnail_url: str | None = THUMB_URL,
    mime_type: str | None = "image/jpeg",
    latitude: float | None = None,
    longitude: float | None = None,
) -> WikimediaImageCandidate:
    return WikimediaImageCandidate(
        title=title,
        description=description,
        creator=creator,
        license_name=license_name,
        license_url=license_url,
        file_page_url=file_page_url,
        original_url=original_url,
        thumbnail_url=thumbnail_url,
        mime_type=mime_type,
        latitude=latitude,
        longitude=longitude,
    )


def _select(
    *candidates: WikimediaImageCandidate,
    place_name: str = PLACE_NAME,
    latitude: float = PLACE_LATITUDE,
    longitude: float = PLACE_LONGITUDE,
) -> WikimediaImageCandidate | None:
    return select_relevant_image(
        place_name=place_name,
        latitude=latitude,
        longitude=longitude,
        candidates=candidates,
    )


def test_exact_title_with_tagaytay_context_is_accepted() -> None:
    assert _select(_candidate()) is not None


def test_relevant_title_with_nearby_geographic_metadata_is_accepted() -> None:
    assert (
        _select(
            _candidate(
                title="File:Balay Dako.jpg",
                description=None,
                latitude=PLACE_LATITUDE + 0.001,
                longitude=PLACE_LONGITUDE,
            )
        )
        is not None
    )


def test_exact_title_without_tagaytay_or_geographic_context_is_rejected() -> None:
    assert (
        _select(
            _candidate(
                title="File:Balay Dako.jpg",
                description=None,
            )
        )
        is None
    )


def test_generic_tagaytay_landscape_is_rejected() -> None:
    assert (
        _select(
            _candidate(
                title="File:Tagaytay landscape.jpg",
                description="A scenic view of Tagaytay City.",
            )
        )
        is None
    )


def test_similar_but_different_establishment_is_rejected() -> None:
    assert (
        _select(
            _candidate(
                title="File:Balay Dako Annex, Tagaytay.jpg",
                description="The annex branch in Tagaytay.",
            )
        )
        is None
    )


def test_missing_identifying_description_or_title_is_rejected() -> None:
    assert (
        _select(
            _candidate(
                title="File:DSC01234.jpg",
                description=None,
            )
        )
        is None
    )


def test_camera_filename_with_a_conflicting_description_is_rejected() -> None:
    assert (
        _select(
            _candidate(
                title="File:DSC01234.jpg",
                description="Balay Dako Annex in Tagaytay City.",
            )
        )
        is None
    )


def test_multiple_candidates_prefer_the_exact_title_over_description_only() -> None:
    exact = _candidate()
    description_only = _candidate(
        title="File:DSC01234.jpg",
        description="Balay Dako in Tagaytay City.",
        original_url="https://upload.wikimedia.org/wikipedia/commons/other.jpg",
        thumbnail_url=(
            "https://upload.wikimedia.org/wikipedia/commons/thumb/"
            "other.jpg/800px-other.jpg"
        ),
    )

    selected = _select(description_only, exact)

    assert selected is exact


def test_no_candidate_with_name_identity_is_rejected() -> None:
    assert (
        _select(
            _candidate(
                title="File:Taal Volcano View, Tagaytay.jpg",
                description="View of Taal from Tagaytay.",
            )
        )
        is None
    )


@pytest.mark.parametrize("mime_type", ["image/svg+xml", "image/gif", None])
def test_unsupported_or_missing_mime_type_is_rejected(
    mime_type: str | None,
) -> None:
    assert _select(_candidate(mime_type=mime_type)) is None


@pytest.mark.parametrize(
    "url",
    [
        "http://upload.wikimedia.org/wikipedia/commons/balay-dako.jpg",
        HTTP_THUMB_URL,
        "https://example.test/balay-dako.jpg",
        "https://upload.wikimedia.org.evil.test/balay-dako.jpg",
        LOOKALIKE_THUMB_URL,
        "https://user:secret@upload.wikimedia.org/wikipedia/commons/balay-dako.jpg",
        CREDENTIAL_THUMB_URL,
        "https://upload.wikimedia.org/",
        "https://thumb.wikimedia.org/",
        "not-a-url",
    ],
)
def test_invalid_or_disallowed_image_urls_are_rejected(url: str) -> None:
    assert _select(_candidate(thumbnail_url=url, original_url=url)) is None


def test_disallowed_file_page_host_is_rejected() -> None:
    assert (
        _select(
            _candidate(
                file_page_url="https://example.test/wiki/File:Balay_Dako.jpg"
            )
        )
        is None
    )


@pytest.mark.parametrize(
    ("creator", "license_name", "license_url"),
    [
        (None, "CC BY-SA 4.0", LICENSE_URL),
        ("Jane Doe", None, LICENSE_URL),
        ("Jane Doe", "CC BY-SA 4.0", None),
        ("Jane Doe", "CC BY-SA 4.0", "http://creativecommons.org/licenses/by/4.0/"),
        ("Jane Doe", "CC BY-SA 4.0", "javascript:alert(1)"),
    ],
)
def test_missing_or_unsafe_attribution_and_license_is_rejected(
    creator: str | None, license_name: str | None, license_url: str | None
) -> None:
    assert (
        _select(
            _candidate(
                creator=creator,
                license_name=license_name,
                license_url=license_url,
            )
        )
        is None
    )


def test_far_geographic_metadata_is_rejected_even_with_tagaytay_text() -> None:
    assert (
        _select(
            _candidate(
                latitude=14.5995,  # Manila, far outside Tagaytay
                longitude=120.9842,
            )
        )
        is None
    )


class FakeClock:
    def __init__(self) -> None:
        self.now = 100.0

    def __call__(self) -> float:
        return self.now

    def advance(self, seconds: float) -> None:
        self.now += seconds


class FakeClient:
    def __init__(
        self,
        *,
        hits: tuple[WikimediaSearchResult, ...] = (
            WikimediaSearchResult(title=TAGAYTAY_TITLE),
        ),
        candidates: tuple[WikimediaImageCandidate, ...] = (_candidate(),),
        error: AppError | None = None,
        gate: asyncio.Event | None = None,
    ) -> None:
        self.hits = hits
        self.candidates = candidates
        self.error = error
        self.gate = gate
        self.search_calls: list[str] = []
        self.metadata_calls: list[tuple[str, ...]] = []
        self.entered = asyncio.Event()

    async def search_files(
        self, *, query: str, limit: int = 5
    ) -> tuple[WikimediaSearchResult, ...]:
        self.search_calls.append(query)
        self.entered.set()
        if self.gate is not None:
            await self.gate.wait()
        if self.error is not None:
            raise self.error
        return self.hits

    async def get_image_metadata(
        self, *, titles: tuple[str, ...]
    ) -> tuple[WikimediaImageCandidate, ...]:
        self.metadata_calls.append(titles)
        if self.error is not None:
            raise self.error
        return self.candidates


async def _resolve(resolver: WikimediaImageResolver):
    return await resolver.resolve(
        provider_place_id="place-balay-dako",
        place_name=PLACE_NAME,
        latitude=PLACE_LATITUDE,
        longitude=PLACE_LONGITUDE,
    )


def _resolved_url(candidate: WikimediaImageCandidate) -> str | None:
    resolver = WikimediaImageResolver(FakeClient(candidates=(candidate,)))
    image = asyncio.run(_resolve(resolver))
    return image.url if image is not None else None


def test_resolver_uses_exact_name_plus_tagaytay_query_and_returns_normalized_image() -> None:
    client = FakeClient()
    resolver = WikimediaImageResolver(client)

    image = asyncio.run(_resolve(resolver))

    assert image is not None
    assert client.search_calls == [
        '"Balay Dako" Tagaytay City Philippines'
    ]
    assert client.metadata_calls == [(TAGAYTAY_TITLE,)]
    assert image.provider == "wikimedia_commons"
    assert image.url == THUMB_URL
    assert image.attribution == "Jane Doe"
    assert image.source_url == FILE_PAGE_URL
    assert image.license_name == "CC BY-SA 4.0"
    assert image.license_url == LICENSE_URL


def test_thumbnail_url_is_preferred_when_both_image_urls_are_valid() -> None:
    assert _resolved_url(_candidate()) == THUMB_URL


def test_original_url_is_used_when_thumbnail_is_missing() -> None:
    assert _resolved_url(_candidate(thumbnail_url=None)) == ORIGINAL_URL


def test_original_url_is_used_when_thumbnail_is_invalid() -> None:
    assert (
        _resolved_url(
            _candidate(
                thumbnail_url="https://thumb.wikimedia.org.evil.test/thumb.jpg"
            )
        )
        == ORIGINAL_URL
    )


def test_no_image_when_both_image_urls_are_invalid() -> None:
    assert (
        _resolved_url(
            _candidate(
                thumbnail_url="http://thumb.wikimedia.org/thumb.jpg",
                original_url="https://upload.wikimedia.org.evil.test/original.jpg",
            )
        )
        is None
    )


def test_successful_result_is_reused_from_cache() -> None:
    client = FakeClient()
    clock = FakeClock()
    resolver = WikimediaImageResolver(
        client, clock=clock, positive_ttl_seconds=100
    )

    first = asyncio.run(_resolve(resolver))
    clock.advance(50)
    second = asyncio.run(_resolve(resolver))

    assert first == second
    assert len(client.search_calls) == 1


def test_negative_result_is_reused_from_shorter_cache() -> None:
    client = FakeClient(hits=())
    clock = FakeClock()
    resolver = WikimediaImageResolver(
        client, clock=clock, negative_ttl_seconds=10
    )

    assert asyncio.run(_resolve(resolver)) is None
    clock.advance(5)
    assert asyncio.run(_resolve(resolver)) is None
    assert len(client.search_calls) == 1


def test_expired_cache_entry_is_refreshed() -> None:
    client = FakeClient()
    clock = FakeClock()
    resolver = WikimediaImageResolver(
        client, clock=clock, positive_ttl_seconds=10
    )

    asyncio.run(_resolve(resolver))
    clock.advance(11)
    asyncio.run(_resolve(resolver))

    assert len(client.search_calls) == 2


def test_concurrent_requests_share_one_in_flight_search() -> None:
    async def run() -> None:
        gate = asyncio.Event()
        client = FakeClient(gate=gate)
        resolver = WikimediaImageResolver(client)

        first = asyncio.create_task(_resolve(resolver))
        await asyncio.wait_for(client.entered.wait(), timeout=1)
        second = asyncio.create_task(_resolve(resolver))
        await asyncio.sleep(0)
        gate.set()

        results = await asyncio.gather(first, second)
        assert results[0] == results[1]
        assert len(client.search_calls) == 1

    asyncio.run(run())


def test_provider_failure_returns_no_image_and_is_cached_as_negative() -> None:
    client = FakeClient(
        error=AppError(
            code="provider_timeout",
            message="The image source took too long.",
            status_code=504,
        )
    )
    resolver = WikimediaImageResolver(client)

    assert asyncio.run(_resolve(resolver)) is None
    assert asyncio.run(_resolve(resolver)) is None
    assert len(client.search_calls) == 1


def test_generic_place_name_skips_the_provider_entirely() -> None:
    client = FakeClient()
    resolver = WikimediaImageResolver(client)

    image = asyncio.run(
        resolver.resolve(
            provider_place_id="place-generic",
            place_name="Cafe",
            latitude=PLACE_LATITUDE,
            longitude=PLACE_LONGITUDE,
        )
    )

    assert image is None
    assert client.search_calls == []


def test_unacceptable_candidate_returns_none() -> None:
    client = FakeClient(
        candidates=(
            replace(
                _candidate(),
                mime_type="image/svg+xml",
            ),
        )
    )
    resolver = WikimediaImageResolver(client)

    assert asyncio.run(_resolve(resolver)) is None
