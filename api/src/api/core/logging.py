"""Standard-library logging setup for the backend.

Uses ``logging`` from the standard library: enough for a local class project, no extra dependency.
Never log secrets, provider URLs containing an API key, or uploaded image bytes. Provider calls use
the `x-api-key` header, but the formatter still redacts key-like query values after formatting as
defense in depth, rather than trusting individual callers or third-party libraries.
"""

import logging
import re

LOG_FORMAT = "%(asctime)s %(levelname)-8s %(name)s: %(message)s"
DATE_FORMAT = "%Y-%m-%dT%H:%M:%S%z"

# Covers ``apiKey`` as well as common spellings used by other providers. The value ends at a query
# separator, whitespace, or quote so surrounding URL context remains readable. Routing waypoints
# are precise user coordinates, so they are redacted for the same reason as credentials.
_SENSITIVE_QUERY_PARAM = re.compile(
    r"(?i)\b(api[_-]?key|access[_-]?token|token|key|waypoints)=([^&\s\"']+)"
)


def redact_secrets(message: str) -> str:
    """Replace key-like and routing-waypoint query values with a fixed marker."""
    return _SENSITIVE_QUERY_PARAM.sub(r"\1=[REDACTED]", message)


class SecretRedactingFormatter(logging.Formatter):
    """Format a log record, then scrub credentials from the final text.

    Formatting first is deliberate: ``httpx`` passes a ``URL`` object through ``%s`` arguments, so a
    filter that only inspected string arguments would miss the rendered URL.
    """

    def format(self, record: logging.LogRecord) -> str:
        return redact_secrets(super().format(record))


def configure_logging(level: str) -> None:
    """Configure the root logger once, replacing handlers from earlier configuration.

    ``force=True`` makes repeated calls (for example in tests) idempotent instead of stacking
    duplicate handlers that print every line twice.
    """
    handler = logging.StreamHandler()
    handler.setFormatter(SecretRedactingFormatter(LOG_FORMAT, DATE_FORMAT))
    logging.basicConfig(level=level, handlers=[handler], force=True)
    # httpx logs complete request URLs at INFO. Routing coordinates are in the query string, so
    # keep that dependency quiet even before the formatter's defensive redaction is applied.
    logging.getLogger("httpx").setLevel(logging.WARNING)
