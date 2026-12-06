"""Offline tests for the Geoapify Place Details client.

``httpx.MockTransport`` replaces the network, so request shape, parsing, and error translation are
tested without a credential or a live provider call.
"""

import asyncio
import json
from pathlib import Path
from typing import Any

import httpx
import pytest

from api.core.errors import AppError
from api.integrations.geoapify import GeoapifyPlacesClient, ProviderPlaceDetail

FIXTURE_PATH = Path(__file__).parent / "fixtures" / "geoapify_place_details.json"
API_KEY = "test-placeholder-not-a-real-key"
PLACE_ID = "test-place-olivarez"


def _payload() -> dict[str, Any]:
    return json.loads(FIXTURE_PATH.read_text(encoding="utf-8"))


def _run_details(
    transport: httpx.MockTransport,
    *,
    place_id: str = PLACE_ID,
    api_key: str = API_KEY,
    details_api_key: str | None = None,
) -> ProviderPlaceDetail | None:
    async def run() -> ProviderPlaceDetail | None:
        async with httpx.AsyncClient(
            base_url="https://api.geoapify.com", transport=transport
        ) as http:
            client = GeoapifyPlacesClient(
                http, api_key, place_details_api_key=details_api_key
            )
            return await client.get_place_details(provider_place_id=place_id)

    return asyncio.run(run())


def test_request_uses_get_place_details_with_id_and_api_key() -> None:
    captured: dict[str, Any] = {}

    def handler(request: httpx.Request) -> httpx.Response:
        captured["method"] = request.method
        captured["path"] = request.url.path
        captured["params"] = dict(request.url.params)
        captured["api_key"] = request.headers["x-api-key"]
        captured["body"] = request.content
        return httpx.Response(200, json=_payload())

    _run_details(httpx.MockTransport(handler))

    assert captured["method"] == "GET"
    assert captured["path"] == "/v2/place-details"
    assert captured["params"] == {"id": PLACE_ID}
    assert captured["api_key"] == API_KEY
    # The documented default features=details is used; no extra paid feature is requested.
    assert "features" not in captured["params"]
    assert captured["body"] == b""


def test_uses_a_separate_details_key_when_configured() -> None:
    captured: dict[str, str] = {}

    def handler(request: httpx.Request) -> httpx.Response:
        captured["api_key"] = request.headers["x-api-key"]
        return httpx.Response(200, json=_payload())

    _run_details(
        httpx.MockTransport(handler),
        api_key="places-key",
        details_api_key="details-key",
    )

    assert captured["api_key"] == "details-key"


def test_parses_documented_fields() -> None:
    transport = httpx.MockTransport(
        lambda _request: httpx.Response(200, json=_payload())
    )

    detail = _run_details(transport)

    assert detail is not None
    assert detail.provider_place_id == PLACE_ID
    assert detail.name == "Olivarez Plaza"
    assert detail.categories == ("commercial.shopping_mall", "commercial")
    assert detail.address.startswith("Tagaytay - Nasugbu Hwy")
    assert (detail.latitude, detail.longitude) == (14.1175347, 120.9619564)
    assert detail.website == "https://example.com/olivarez-plaza"
    assert detail.opening_hours == "Mo-Su 10:00-21:00"
    assert detail.description == "Synthetic fixture description for offline tests."
    assert detail.image is not None
    assert detail.image.url == (
        "https://upload.wikimedia.org/wikipedia/commons/example-olivarez.jpg"
    )
    assert detail.image.source_reference == "Category:Olivarez Plaza"
    assert detail.image.attribution == "© OpenStreetMap contributors"
    assert detail.image.source_url == "https://www.openstreetmap.org/copyright"
    assert detail.image.license == "Open Database License"


def test_missing_optional_fields_are_none_and_address_falls_back() -> None:
    payload = _payload()
    properties = payload["features"][0]["properties"]
    for key in (
        "name",
        "categories",
        "formatted",
        "website",
        "opening_hours",
        "description",
        "wiki_and_media",
        "datasource",
    ):
        properties.pop(key)

    detail = _run_details(
        httpx.MockTransport(lambda _request: httpx.Response(200, json=payload))
    )

    assert detail is not None
    assert detail.name is None
    assert detail.categories == ()
    assert detail.address == "Tagaytay - Nasugbu Hwy"
    assert detail.website is None
    assert detail.opening_hours is None
    assert detail.description is None
    assert detail.image is None


@pytest.mark.parametrize(
    "media",
    [
        "https://example.test/not-an-object.jpg",
        {"image": 42, "wikimedia_commons": ["Category:Broken"]},
        {"image": "   ", "wikimedia_commons": None},
    ],
)
def test_malformed_media_metadata_does_not_fail_the_place(media: object) -> None:
    payload = _payload()
    payload["features"][0]["properties"]["wiki_and_media"] = media

    detail = _run_details(
        httpx.MockTransport(lambda _request: httpx.Response(200, json=payload))
    )

    assert detail is not None
    assert detail.name == "Olivarez Plaza"
    assert detail.image is None


def test_missing_attribution_is_preserved_as_absent() -> None:
    payload = _payload()
    properties = payload["features"][0]["properties"]
    properties.pop("datasource")
    properties["wiki_and_media"].pop("wikimedia_commons")

    detail = _run_details(
        httpx.MockTransport(lambda _request: httpx.Response(200, json=payload))
    )

    assert detail is not None
    assert detail.image is not None
    assert detail.image.attribution is None
    assert detail.image.source_url is None
    assert detail.image.license is None


def test_empty_features_means_the_place_is_unavailable() -> None:
    transport = httpx.MockTransport(
        lambda _request: httpx.Response(
            200, json={"type": "FeatureCollection", "features": []}
        )
    )

    assert _run_details(transport) is None


@pytest.mark.parametrize("status_code", [400, 404])
def test_invalid_or_missing_place_returns_none(status_code: int) -> None:
    transport = httpx.MockTransport(
        lambda _request: httpx.Response(
            status_code, json={"message": "Invalid Place ID"}
        )
    )

    assert _run_details(transport) is None


@pytest.mark.parametrize("field", ["lat", "lon"])
def test_missing_coordinates_are_a_provider_error(field: str) -> None:
    payload = _payload()
    payload["features"][0]["properties"].pop(field)
    transport = httpx.MockTransport(lambda _request: httpx.Response(200, json=payload))

    with pytest.raises(AppError) as exc_info:
        _run_details(transport)

    assert exc_info.value.code == "provider_error"
    assert exc_info.value.status_code == 502


@pytest.mark.parametrize(
    "payload",
    [
        {"type": "FeatureCollection", "features": [{"type": "Feature"}]},
        {
            "type": "FeatureCollection",
            "features": [
                {
                    "type": "Feature",
                    "properties": {"place_id": "", "lat": 14.1, "lon": 120.9},
                }
            ],
        },
        {"type": "not-a-collection"},
    ],
)
def test_malformed_payload_is_a_provider_error(payload: dict[str, Any]) -> None:
    transport = httpx.MockTransport(lambda _request: httpx.Response(200, json=payload))

    with pytest.raises(AppError) as exc_info:
        _run_details(transport)

    assert exc_info.value.code == "provider_error"
    assert exc_info.value.status_code == 502


def test_429_maps_to_quota_exceeded() -> None:
    transport = httpx.MockTransport(
        lambda _request: httpx.Response(429, json={"message": "Quota exceeded"})
    )

    with pytest.raises(AppError) as exc_info:
        _run_details(transport)

    assert exc_info.value.code == "quota_exceeded"
    assert exc_info.value.status_code == 429
    assert "Quota exceeded" not in exc_info.value.message


@pytest.mark.parametrize("status_code", [401, 500, 503])
def test_other_non_200_statuses_map_to_provider_error(status_code: int) -> None:
    transport = httpx.MockTransport(
        lambda _request: httpx.Response(
            status_code, json={"message": "provider detail"}
        )
    )

    with pytest.raises(AppError) as exc_info:
        _run_details(transport)

    assert exc_info.value.code == "provider_error"
    assert exc_info.value.status_code == 502
    assert "provider detail" not in exc_info.value.message


def test_timeout_maps_to_provider_timeout() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        raise httpx.ReadTimeout("timed out", request=request)

    with pytest.raises(AppError) as exc_info:
        _run_details(httpx.MockTransport(handler))

    assert exc_info.value.code == "provider_timeout"
    assert exc_info.value.status_code == 504


def test_transport_failure_maps_to_provider_error() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        raise httpx.ConnectError("connection refused", request=request)

    with pytest.raises(AppError) as exc_info:
        _run_details(httpx.MockTransport(handler))

    assert exc_info.value.code == "provider_error"
    assert exc_info.value.status_code == 502
