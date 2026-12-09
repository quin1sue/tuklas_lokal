"""Unit tests for place-details orchestration.

The service is tested with a recording fake client, so no provider code or network is involved.
"""

import asyncio
from typing import Any

import pytest

from api.content.loader import load_boundary
from api.core.errors import AppError
from api.integrations.geoapify import ProviderPlaceDetail, ProviderPlaceImage
from api.schemas.place import AppCategory, PlaceImage
from api.services.place_details import get_place_detail

OLIVAREZ_PLAZA = (14.1175347, 120.9619564)  # (latitude, longitude), inside
ALFONSO_CAVITE = (14.1380464, 120.8554205)  # outside Tagaytay


def _detail(
    *,
    place_id: str = "inside",
    latitude: float = OLIVAREZ_PLAZA[0],
    longitude: float = OLIVAREZ_PLAZA[1],
    name: str | None = "Somewhere",
    categories: tuple[str, ...] = (),
    address: str | None = "Some address",
    website: str | None = None,
    opening_hours: str | None = None,
    description: str | None = None,
    image: ProviderPlaceImage | None = None,
) -> ProviderPlaceDetail:
    return ProviderPlaceDetail(
        provider_place_id=place_id,
        name=name,
        categories=categories,
        address=address,
        latitude=latitude,
        longitude=longitude,
        website=website,
        opening_hours=opening_hours,
        description=description,
        image=image,
    )


class RecordingClient:
    def __init__(
        self,
        detail: ProviderPlaceDetail | None = None,
        *,
        error: AppError | None = None,
    ) -> None:
        self.detail = detail
        self.error = error
        self.called_with: str | None = None

    async def get_place_details(
        self, *, provider_place_id: str
    ) -> ProviderPlaceDetail | None:
        self.called_with = provider_place_id
        if self.error is not None:
            raise self.error
        return self.detail


class FakeImageFallback:
    def __init__(
        self,
        image: PlaceImage | None = None,
        *,
        error: Exception | None = None,
    ) -> None:
        self.image = image
        self.error = error
        self.calls: list[dict[str, Any]] = []

    async def resolve(self, **kwargs: Any) -> PlaceImage | None:
        self.calls.append(kwargs)
        if self.error is not None:
            raise self.error
        return self.image


def _get_detail(
    client: RecordingClient,
    *,
    place_id: str = "inside",
    image_fallback: FakeImageFallback | None = None,
):
    return asyncio.run(
        get_place_detail(
            client=client,
            boundary=load_boundary(),
            provider_place_id=place_id,
            image_fallback=image_fallback,
        )
    )


def test_normalizes_documented_fields_and_category() -> None:
    client = RecordingClient(
        _detail(
            categories=("commercial.shopping_mall", "commercial"),
            website="https://example.com/place",
            opening_hours="Mo-Su 10:00-21:00",
            description="A place.",
        )
    )

    place = _get_detail(client)

    assert client.called_with == "inside"
    assert place.provider_place_id == "inside"
    assert place.name == "Somewhere"
    assert place.app_category is AppCategory.SHOPPING
    assert place.address == "Some address"
    assert (place.latitude, place.longitude) == OLIVAREZ_PLAZA
    assert place.website == "https://example.com/place"
    assert place.opening_hours == "Mo-Su 10:00-21:00"
    assert place.description == "A place."


def test_unmapped_categories_produce_no_app_category() -> None:
    place = _get_detail(RecordingClient(_detail(categories=("building.yes",))))

    assert place.app_category is None


def test_place_outside_tagaytay_is_rejected() -> None:
    client = RecordingClient(
        _detail(latitude=ALFONSO_CAVITE[0], longitude=ALFONSO_CAVITE[1])
    )

    with pytest.raises(AppError) as exc_info:
        _get_detail(client)

    assert exc_info.value.code == "out_of_scope"
    assert exc_info.value.details == {
        "latitude": ALFONSO_CAVITE[0],
        "longitude": ALFONSO_CAVITE[1],
        "supported_area": "Tagaytay City",
    }


def test_unavailable_place_is_a_no_results_error() -> None:
    with pytest.raises(AppError) as exc_info:
        _get_detail(RecordingClient(None))

    assert exc_info.value.code == "no_results"
    assert exc_info.value.status_code == 404


def test_provider_errors_propagate_unchanged() -> None:
    error = AppError(
        code="quota_exceeded",
        message="The place service has reached its usage limit.",
        status_code=429,
    )

    with pytest.raises(AppError) as exc_info:
        _get_detail(RecordingClient(error=error))

    assert exc_info.value is error


def test_unnamed_place_falls_back_to_address() -> None:
    place = _get_detail(
        RecordingClient(_detail(name=None, address="Tagaytay, Cavite"))
    )

    assert place.name == "Tagaytay, Cavite"


def test_optional_https_image_and_source_are_normalized() -> None:
    image = ProviderPlaceImage(
        url="https://upload.wikimedia.org/wikipedia/commons/place.jpg",
        source_reference="Category:Place",
        attribution="© OpenStreetMap contributors",
        source_url="https://www.openstreetmap.org/copyright",
        license="Open Database License",
    )

    place = _get_detail(RecordingClient(_detail(image=image)))

    assert place.image is not None
    assert place.image.url == "https://upload.wikimedia.org/wikipedia/commons/place.jpg"
    assert place.image.provider == "geoapify"
    assert place.image.attribution == (
        "Wikimedia Commons: Category:Place · © OpenStreetMap contributors"
    )
    assert place.image.source_url == "https://www.openstreetmap.org/copyright"
    # The provider's datasource license covers place data, not the photograph.
    assert place.image.license_name is None
    assert place.image.license_url is None


@pytest.mark.parametrize(
    "url",
    [
        "http://example.test/place.jpg",
        "ftp://example.test/place.jpg",
        "javascript:alert(1)",
        "/relative/place.jpg",
        "https://user:secret@example.test/place.jpg",
        "https://example.test/place image.jpg",
        "https://",
        "https://example.test:not-a-port/place.jpg",
    ],
)
def test_unsafe_or_invalid_image_urls_are_omitted(url: str) -> None:
    place = _get_detail(
        RecordingClient(
            _detail(
                image=ProviderPlaceImage(
                    url=url,
                    attribution="© OpenStreetMap contributors",
                )
            )
        )
    )

    assert place.image is None


def test_image_without_attribution_stays_optional_and_unfabricated() -> None:
    place = _get_detail(
        RecordingClient(
            _detail(
                image=ProviderPlaceImage(
                    url="https://example.test/place.jpg",
                )
            )
        )
    )

    assert place.image is not None
    assert place.image.attribution is None
    assert place.image.source_url is None


WIKIMEDIA_IMAGE = PlaceImage(
    url="https://upload.wikimedia.org/wikipedia/commons/balay-dako.jpg",
    provider="wikimedia_commons",
    attribution="Jane Doe",
    source_url="https://commons.wikimedia.org/wiki/File:Balay_Dako.jpg",
    license_name="CC BY-SA 4.0",
    license_url="https://creativecommons.org/licenses/by-sa/4.0/",
)


def test_geoapify_image_is_preferred_without_calling_wikimedia() -> None:
    fallback = FakeImageFallback(WIKIMEDIA_IMAGE)
    geoapify_image = ProviderPlaceImage(
        url="https://example.test/geoapify.jpg"
    )

    place = _get_detail(
        RecordingClient(_detail(image=geoapify_image)),
        image_fallback=fallback,
    )

    assert place.image is not None
    assert place.image.url == "https://example.test/geoapify.jpg"
    assert place.image.provider == "geoapify"
    assert fallback.calls == []


def test_wikimedia_is_used_when_geoapify_has_no_image() -> None:
    fallback = FakeImageFallback(WIKIMEDIA_IMAGE)

    place = _get_detail(
        RecordingClient(_detail(name="Balay Dako")),
        image_fallback=fallback,
    )

    assert place.image == WIKIMEDIA_IMAGE
    assert fallback.calls == [
        {
            "provider_place_id": "inside",
            "place_name": "Balay Dako",
            "latitude": OLIVAREZ_PLAZA[0],
            "longitude": OLIVAREZ_PLAZA[1],
        }
    ]


def test_wikimedia_is_used_when_geoapify_image_url_is_invalid() -> None:
    fallback = FakeImageFallback(WIKIMEDIA_IMAGE)
    unsafe_image = ProviderPlaceImage(url="http://example.test/place.jpg")

    place = _get_detail(
        RecordingClient(_detail(image=unsafe_image)),
        image_fallback=fallback,
    )

    assert place.image == WIKIMEDIA_IMAGE
    assert len(fallback.calls) == 1


def test_no_image_when_both_providers_have_nothing_suitable() -> None:
    fallback = FakeImageFallback(None)

    place = _get_detail(
        RecordingClient(_detail()),
        image_fallback=fallback,
    )

    assert place.image is None
    assert len(fallback.calls) == 1


def test_wikimedia_failure_does_not_break_place_details() -> None:
    fallback = FakeImageFallback(
        error=AppError(
            code="provider_timeout",
            message="The image source took too long.",
            status_code=504,
        )
    )

    place = _get_detail(
        RecordingClient(_detail(name="Balay Dako")),
        image_fallback=fallback,
    )

    assert place.name == "Balay Dako"
    assert place.image is None


def test_wikimedia_rate_limit_does_not_break_place_details() -> None:
    fallback = FakeImageFallback(
        error=AppError(
            code="quota_exceeded",
            message="The image source has reached its request limit.",
            status_code=429,
        )
    )

    place = _get_detail(
        RecordingClient(_detail(name="Balay Dako")),
        image_fallback=fallback,
    )

    assert place.name == "Balay Dako"
    assert place.image is None
