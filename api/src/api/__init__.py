"""Tuklas Lokal backend package.

Identity constants live here so the app metadata and the health response cannot drift apart.
``__version__`` must match ``[project].version`` in ``pyproject.toml``.
"""

SERVICE_NAME = "tuklas-lokal-api"
__version__ = "0.1.0"

__all__ = ["SERVICE_NAME", "__version__"]
