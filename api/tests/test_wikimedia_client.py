"""Offline tests for the Wikimedia Commons MediaWiki client."""

import asyncio
from typing import Any

import httpx
import pytest

from api.core.errors import AppError
from api.integrations.wikimedia import WikimediaCommonsClient

API_URL = "https://commons.wikimedia.org/w/api.php"
SEARCH_QUERY = '"Balay Dako" Tagaytay City Philippines'


def _search_payload(*titles: str) -> dict[str, Any]:
    return {
        "batchcomplete": "",
        "query": {
            "search": [
                {"ns": 6, "title": title, "pageid": index + 1}
                for index, title in enumerate(titles)
            ]
        },
    }


def _metadata_payload() -> dict[str, Any]:
    return {
        "batchcomplete": "",
        "query": {
            "pages": {
                "1": {
                    "pageid": 1,
                    "ns": 6,
                    "title": "File:Balay Dako, Tagaytay.jpg",
                    "imageinfo": [
                        {
                            "url": (
                                "https://upload.wikimedia.org/wikipedia/commons/"
                                "balay-dako.jpg"
                            ),
                            "descriptionurl": (
                                "https://commons.wikimedia.org/wiki/"
                                "File:Balay_Dako,_Tagaytay.jpg"
                            ),
                            "thumburl": (
                                "https://upload.wikimedia.org/wikipedia/commons/thumb/"
                                "balay-dako.jpg/800px-balay-dako.jpg"
                            ),
                            "mime": "image/jpeg",
                            "width": 2000,
                            "height": 1200,
                            "extmetadata": {
                                "ImageDescription": {
                                    "value": "<p>A <b>restaurant</b> in Tagaytay.</p>"
                                },
                                "Artist": {
                                    "value": '<a href="https://example.test">Jane Doe</a>'
                                },
                                "LicenseShortName": {"value": "CC BY-SA 4.0"},
                                "LicenseUrl": {
                                    "value": (
                                        "https://creativecommons.org/licenses/by-sa/4.0/"
                                    )
                                },
                                "GPSLatitude": {"value": "14.1175"},
                                "GPSLongitude": {"value": "120.9620"},
                            },
                        }
                    ],
                }
            }
        },
    }


def _run(
    handler: httpx.MockTransport,
    operation: str,
) -> object:
    async def run() -> object:
        async with httpx.AsyncClient(transport=handler) as http:
            client = WikimediaCommonsClient(API_URL, http)
            if operation == "search":
                return await client.search_files(query=SEARCH_QUERY)
            return await client.get_image_metadata(
                titles=("File:Balay Dako, Tagaytay.jpg",)
            )

    return asyncio.run(run())


def test_search_uses_file_namespace_bounded_query_and_identifying_user_agent() -> None:
    captured: dict[str, Any] = {}

    def handler(request: httpx.Request) -> httpx.Response:
        captured["method"] = request.method
        captured["url"] = str(request.url.copy_with(query=None))
        captured["params"] = dict(request.url.params)
        captured["user_agent"] = request.headers.get("user-agent")
        return httpx.Response(200, json=_search_payload("File:Balay Dako.jpg"))

    results = _run(httpx.MockTransport(handler), "search")

    assert captured["method"] == "GET"
    assert captured["url"] == API_URL
    assert captured["params"] == {
        "action": "query",
        "list": "search",
        "srnamespace": "6",
        "srsearch": SEARCH_QUERY,
        "srlimit": "5",
        "format": "json",
    }
    assert captured["user_agent"].startswith("TuklasLokal/")
    assert "api_key" not in captured
    assert results[0].title == "File:Balay Dako.jpg"


def test_empty_file_search_is_a_valid_empty_result() -> None:
    transport = httpx.MockTransport(
        lambda _request: httpx.Response(200, json=_search_payload())
    )

    assert _run(transport, "search") == ()


def test_metadata_requests_bounded_imageinfo_fields_and_parses_optional_values() -> None:
    captured: dict[str, Any] = {}

    def handler(request: httpx.Request) -> httpx.Response:
        captured["params"] = dict(request.url.params)
        return httpx.Response(200, json=_metadata_payload())

    candidates = _run(httpx.MockTransport(handler), "metadata")

    params = captured["params"]
    assert params["action"] == "query"
    assert params["prop"] == "imageinfo"
    assert params["titles"] == "File:Balay Dako, Tagaytay.jpg"
    assert params["iiprop"] == "url|mime|size|extmetadata"
    assert params["iiurlwidth"] == "800"
    assert params["format"] == "json"
    assert "iiextmetadatafilter" in params
    assert "LicenseShortName" in params["iiextmetadatafilter"]
    assert "GPSLatitude" in params["iiextmetadatafilter"]

    candidate = candidates[0]
    assert candidate.title == "File:Balay Dako, Tagaytay.jpg"
    assert candidate.description == "A restaurant in Tagaytay."
    assert candidate.creator == "Jane Doe"
    assert candidate.license_name == "CC BY-SA 4.0"
    assert candidate.license_url == (
        "https://creativecommons.org/licenses/by-sa/4.0/"
    )
    assert candidate.file_page_url.startswith(
        "https://commons.wikimedia.org/wiki/File:"
    )
    assert candidate.thumbnail_url.endswith("/800px-balay-dako.jpg")
    assert candidate.mime_type == "image/jpeg"
    assert (candidate.latitude, candidate.longitude) == (14.1175, 120.9620)


def test_missing_optional_metadata_is_preserved_as_absent() -> None:
    payload = _metadata_payload()
    info = payload["query"]["pages"]["1"]["imageinfo"][0]
    info.pop("thumburl")
    info.pop("descriptionurl")
    info["extmetadata"] = {}

    transport = httpx.MockTransport(
        lambda _request: httpx.Response(200, json=payload)
    )
    candidates = _run(transport, "metadata")

    candidate = candidates[0]
    assert candidate.thumbnail_url is None
    assert candidate.file_page_url is None
    assert candidate.description is None
    assert candidate.creator is None
    assert candidate.license_name is None
    assert candidate.license_url is None
    assert candidate.latitude is None
    assert candidate.longitude is None


def test_pages_without_imageinfo_are_skipped() -> None:
    payload = {
        "query": {
            "pages": {
                "1": {"title": "File:No metadata.jpg", "imageinfo": []}
            }
        }
    }
    transport = httpx.MockTransport(
        lambda _request: httpx.Response(200, json=payload)
    )

    assert _run(transport, "metadata") == ()


def test_malformed_json_is_a_provider_error() -> None:
    transport = httpx.MockTransport(
        lambda _request: httpx.Response(200, content=b"not-json")
    )

    with pytest.raises(AppError) as exc_info:
        _run(transport, "search")

    assert exc_info.value.code == "provider_error"
    assert exc_info.value.status_code == 502


@pytest.mark.parametrize(
    "payload",
    [
        {"query": {"search": "not-a-list"}},
        {"query": {"search": [{"title": ""}]}},
        {"unexpected": "shape"},
    ],
)
def test_malformed_search_payload_is_a_provider_error(
    payload: dict[str, Any],
) -> None:
    transport = httpx.MockTransport(
        lambda _request: httpx.Response(200, json=payload)
    )

    with pytest.raises(AppError) as exc_info:
        _run(transport, "search")

    assert exc_info.value.code == "provider_error"


def test_http_429_maps_to_quota_exceeded() -> None:
    transport = httpx.MockTransport(
        lambda _request: httpx.Response(429, json={"error": {"code": "ratelimited"}})
    )

    with pytest.raises(AppError) as exc_info:
        _run(transport, "search")

    assert exc_info.value.code == "quota_exceeded"
    assert exc_info.value.status_code == 429


def test_api_ratelimited_error_maps_to_quota_exceeded() -> None:
    transport = httpx.MockTransport(
        lambda _request: httpx.Response(
            200, json={"error": {"code": "ratelimited", "info": "slow down"}}
        )
    )

    with pytest.raises(AppError) as exc_info:
        _run(transport, "search")

    assert exc_info.value.code == "quota_exceeded"
    assert "slow down" not in exc_info.value.message


@pytest.mark.parametrize("status_code", [403, 500, 503])
def test_other_http_errors_map_to_provider_error(status_code: int) -> None:
    transport = httpx.MockTransport(
        lambda _request: httpx.Response(
            status_code, json={"error": {"code": "upstream"}}
        )
    )

    with pytest.raises(AppError) as exc_info:
        _run(transport, "search")

    assert exc_info.value.code == "provider_error"
    assert exc_info.value.status_code == 502


def test_timeout_maps_to_provider_timeout() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        raise httpx.ReadTimeout("timed out", request=request)

    with pytest.raises(AppError) as exc_info:
        _run(httpx.MockTransport(handler), "search")

    assert exc_info.value.code == "provider_timeout"
    assert exc_info.value.status_code == 504


def test_transport_failure_maps_to_provider_error() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        raise httpx.ConnectError("connection refused", request=request)

    with pytest.raises(AppError) as exc_info:
        _run(httpx.MockTransport(handler), "search")

    assert exc_info.value.code == "provider_error"


def test_rejects_a_non_https_configured_endpoint() -> None:
    async def run() -> None:
        async with httpx.AsyncClient() as http:
            WikimediaCommonsClient("http://commons.wikimedia.org/w/api.php", http)

    with pytest.raises(ValueError):
        asyncio.run(run())
