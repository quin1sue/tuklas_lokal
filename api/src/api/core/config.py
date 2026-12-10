"""Application settings, read from environment variables and an optional local ``.env``.

Precedence follows ``pydantic-settings``: real environment variables win over ``.env`` values.
Provider credentials are declared here but enforced in the integration that uses them: the lifespan
requires ``GEOAPIFY_PLACES_API_KEY`` because place search and routing cannot work without it. Place
Details uses ``GEOAPIFY_PLACE_DETAILS_API_KEY`` when it is set and otherwise falls back to the Places
key, because a Geoapify project key works across its APIs. Routing also reuses the Places key.
Geocoding stays deferred. ``AI_API_KEY`` is
required for the Identify endpoint, but its absence does not prevent the rest of the local backend
from starting; Identify returns an explicit ``ai_error`` until it is configured.
"""

from functools import lru_cache
from typing import Literal

from pydantic import SecretStr
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """Backend configuration.

    Field names map to upper-case environment variables: ``app_env`` reads ``APP_ENV``. Credentials
    use :class:`~pydantic.SecretStr` so printing or logging the settings object never reveals a key.
    """

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    app_env: Literal["development", "test", "production"] = "development"
    log_level: Literal["DEBUG", "INFO", "WARNING", "ERROR", "CRITICAL"] = "INFO"

    # Local bind address/port. Keep loopback unless device testing on the LAN needs otherwise.
    api_host: str = "127.0.0.1"
    api_port: int = 8000

    # Provider credentials. Backend-only, never logged. The Places key is required and is also
    # reused for Routing; Geoapify project keys work across its APIs.
    geoapify_places_api_key: SecretStr | None = None
    geoapify_geocoding_api_key: SecretStr | None = None
    geoapify_place_details_api_key: SecretStr | None = None
    ai_api_key: SecretStr | None = None
    # Credential-free MediaWiki Action API endpoint for the conservative image fallback. The
    # integration rejects a non-HTTPS URL or one containing credentials.
    wikimedia_commons_api: str = "https://commons.wikimedia.org/w/api.php"
    # Gemini image-clue extraction. The model is configurable so it can be changed without touching
    # code; the default is the low-cost, image-capable Flash-Lite model verified on 2026-12-01.
    ai_model: str = "gemini-3.5-flash-lite"
    ai_timeout_seconds: float = 30.0
    identify_timeout_seconds: float = 45.0
    ai_max_image_bytes: int = 8 * 1024 * 1024
    ai_max_image_pixels: int = 40_000_000


@lru_cache
def get_settings() -> Settings:
    """Return one cached ``Settings`` instance for the process lifetime."""
    return Settings()
