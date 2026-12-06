"""Tests for credential-safe log formatting."""

import logging

from httpx import URL

from api.core.logging import DATE_FORMAT, LOG_FORMAT, SecretRedactingFormatter

SECRET = "test-provider-secret"


def test_formatter_redacts_provider_query_credentials() -> None:
    formatter = SecretRedactingFormatter(LOG_FORMAT, DATE_FORMAT)
    record = logging.LogRecord(
        name="httpx",
        level=logging.INFO,
        pathname=__file__,
        lineno=1,
        msg='HTTP Request: %s %s "%s %d %s"',
        args=(
            "POST",
            URL(
                "https://api.geoapify.com/v2/places"
                f"?apiKey={SECRET}&limit=10"
            ),
            "HTTP/1.1",
            200,
            "OK",
        ),
        exc_info=None,
    )

    rendered = formatter.format(record)

    assert SECRET not in rendered
    assert "apiKey=[REDACTED]" in rendered
    assert "limit=10" in rendered


def test_formatter_redacts_precise_routing_waypoints() -> None:
    formatter = SecretRedactingFormatter(LOG_FORMAT, DATE_FORMAT)
    record = logging.LogRecord(
        name="httpx",
        level=logging.INFO,
        pathname=__file__,
        lineno=1,
        msg="HTTP Request: %s %s",
        args=(
            "GET",
            URL(
                "https://api.geoapify.com/v1/routing"
                "?waypoints=14.1202458,120.9986030|14.1247424,120.9986030"
                "&mode=walk&format=geojson&units=metric"
            ),
        ),
        exc_info=None,
    )

    rendered = formatter.format(record)

    assert "14.1202458" not in rendered
    assert "120.9986030" not in rendered
    assert "waypoints=[REDACTED]" in rendered
    assert "mode=walk" in rendered
