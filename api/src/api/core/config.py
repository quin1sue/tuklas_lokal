"""Application settings, read from environment variables and an optional local ``.env``.

Precedence follows ``pydantic-settings``: real environment variables win over ``.env`` values.
Provider credentials are declared here but enforced in the integration that uses them: the lifespan
requires ``GEOAPIFY_PLACES_API_KEY`` because place search cannot work without it. Place Details
uses ``GEOAPIFY_PLACE_DETAILS_API_KEY`` when it is set and otherwise falls back to the Places key,
because a Geoapify project key works across its APIs. Geocoding and AI keys stay optional until
their slices.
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

    # Provider credentials. Backend-only, never logged. Only the Places key is required today.
    geoapify_places_api_key: SecretStr | None = None
    geoapify_geocoding_api_key: SecretStr | None = None
    geoapify_place_details_api_key: SecretStr | None = None
    ai_api_key: SecretStr | None = None


@lru_cache
def get_settings() -> Settings:
    """Return one cached ``Settings`` instance for the process lifetime."""
    return Settings()
