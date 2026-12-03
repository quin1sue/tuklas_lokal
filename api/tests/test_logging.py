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
