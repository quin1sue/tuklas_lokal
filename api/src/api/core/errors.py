"""App-owned error taxonomy and exception handlers.

Handlers live here so the envelope is applied consistently, and so future routers only need to raise
:class:`AppError` (or let Pydantic validation fail) to produce a predictable response.
"""

import logging
from typing import Literal

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from pydantic import JsonValue
from starlette.exceptions import HTTPException as StarletteHTTPException

logger = logging.getLogger(__name__)

ErrorCode = Literal[
    "invalid_request",
    "out_of_scope",
    "no_results",
    "provider_error",
    "provider_timeout",
    "quota_exceeded",
    "ai_error",
    "invalid_image",
    "rate_limited",
    "internal_error",
]

INTERNAL_ERROR_MESSAGE = "An unexpected error occurred. Please try again."


class AppError(Exception):
    """A failure with a stable code and a user-safe message."""

    def __init__(
        self,
        code: ErrorCode,
        message: str,
        *,
        status_code: int = 400,
        details: JsonValue | None = None,
    ) -> None:
        super().__init__(message)
        self.code = code
        self.message = message
        self.status_code = status_code
        self.details = details


def error_payload(
    code: ErrorCode, message: str, details: JsonValue | None = None
) -> dict[str, JsonValue]:
    body: dict[str, JsonValue] = {"code": code, "message": message}
    if details is not None:
        body["details"] = details
    return {"error": body}


async def app_error_handler(_request: Request, exc: AppError) -> JSONResponse:
    return JSONResponse(
        status_code=exc.status_code,
        content=error_payload(exc.code, exc.message, exc.details),
    )


async def validation_error_handler(
    _request: Request, exc: RequestValidationError
) -> JSONResponse:
    issues = [
        {
            "field": ".".join(str(part) for part in error["loc"]),
            "message": error["msg"],
            "type": error["type"],
        }
        for error in exc.errors()
    ]
    return JSONResponse(
        status_code=422,
        content=error_payload(
            "invalid_request", "The request contains invalid fields.", issues
        ),
    )


async def http_exception_handler(
    _request: Request, exc: StarletteHTTPException
) -> JSONResponse:
    """Map framework HTTP errors (404/405/...) into the same envelope."""
    if exc.status_code == 404:
        code: ErrorCode = "invalid_request"
        message = "Endpoint not found."
    elif exc.status_code == 405:
        code = "invalid_request"
        message = "Method not allowed for this endpoint."
    elif exc.status_code == 429:
        code = "rate_limited"
        message = "Too many requests. Please wait before retrying."
    elif exc.status_code >= 500:
        code = "internal_error"
        message = INTERNAL_ERROR_MESSAGE
    else:
        code = "invalid_request"
        message = str(exc.detail)

    return JSONResponse(
        status_code=exc.status_code,
        content=error_payload(code, message),
        headers=exc.headers,
    )


async def unhandled_exception_handler(
    _request: Request, exc: Exception
) -> JSONResponse:
    """Last resort: log the traceback server-side, return a generic envelope."""
    logger.error("Unhandled %s", type(exc).__name__, exc_info=exc)
    return JSONResponse(
        status_code=500,
        content=error_payload("internal_error", INTERNAL_ERROR_MESSAGE),
    )


def register_exception_handlers(app: FastAPI) -> None:
    app.add_exception_handler(AppError, app_error_handler)
    app.add_exception_handler(RequestValidationError, validation_error_handler)
    app.add_exception_handler(StarletteHTTPException, http_exception_handler)
    app.add_exception_handler(Exception, unhandled_exception_handler)
