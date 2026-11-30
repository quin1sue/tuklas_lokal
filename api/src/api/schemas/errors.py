"""Public error contract.

Every failure the client can observe uses this envelope. ``code`` is the stable machine-readable
value from the taxonomy in ``docs/ARCHITECTURE.md``; ``message`` is user-safe text. Provider text,
stack traces, keys, and full provider URLs are never placed here.
"""

from pydantic import BaseModel, Field, JsonValue


class ErrorBody(BaseModel):
    code: str = Field(
        description="Stable machine-readable code from the API error taxonomy.",
        examples=["out_of_scope"],
    )
    message: str = Field(
        description="User-safe explanation. Safe to display; contains no provider or internal detail.",
        examples=["Only places inside Tagaytay City are available."],
    )
    details: JsonValue | None = Field(
        default=None,
        description="Optional structured context that is safe for clients, e.g. field errors or "
        "the supported area name.",
    )


class ErrorEnvelope(BaseModel):
    error: ErrorBody


class ValidationIssue(BaseModel):
    """One invalid request field. Echoes the locator and reason, never the submitted value."""

    field: str = Field(examples=["query.latitude"])
    message: str = Field(examples=["Input should be less than or equal to 90"])
    type: str = Field(examples=["less_than_equal"])
