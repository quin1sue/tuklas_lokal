"""Standard-library logging setup for the backend.

Uses ``logging`` from the standard library: enough for a local class project, no extra dependency.
Never log secrets, provider URLs containing an API key, or uploaded image bytes.
"""

import logging

LOG_FORMAT = "%(asctime)s %(levelname)-8s %(name)s: %(message)s"
DATE_FORMAT = "%Y-%m-%dT%H:%M:%S%z"


def configure_logging(level: str) -> None:
    """Configure the root logger once, replacing handlers from earlier configuration.

    ``force=True`` makes repeated calls (for example in tests) idempotent instead of stacking
    duplicate handlers that print every line twice.
    """
    logging.basicConfig(
        level=level,
        format=LOG_FORMAT,
        datefmt=DATE_FORMAT,
        force=True,
    )
