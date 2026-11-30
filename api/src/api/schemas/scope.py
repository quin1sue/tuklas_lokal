"""Scope-check response contract."""

from pydantic import BaseModel, Field


class ScopeCheckResponse(BaseModel):
    in_scope: bool = Field(
        description="True when the coordinate is inside the supported area. False is a normal "
        "answer, not an error."
    )
    area: str = Field(
        description="Name of the supported area these coordinates were checked against.",
        examples=["Tagaytay City"],
    )
    attribution: str = Field(
        description="Required credit for the boundary data.",
        examples=["© OpenStreetMap contributors"],
    )
