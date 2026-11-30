"""Health-check response contract.

The public contract is this app-owned model, never a raw framework or provider payload.
"""

from typing import Literal

from pydantic import BaseModel, Field


class HealthResponse(BaseModel):
    """Result of a liveness check against the API process."""

    status: Literal["ok"] = Field(
        description="Liveness marker. Only 'ok' is returned when the API is responding.",
        examples=["ok"],
    )
    service: str = Field(
        description="Stable service identifier, useful when several local services run at once.",
        examples=["tuklas-lokal-api"],
    )
    version: str = Field(
        description="Backend application version.",
        examples=["0.1.0"],
    )
