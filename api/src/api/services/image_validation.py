"""Validate uploaded images without persisting them.

The MIME type is only a claim. Pillow re-opens and decodes the bytes to confirm that the upload is a
real image, that its detected format matches the declared content type, and that it is not a
decompression bomb. Reading is chunked and capped so an oversized file cannot be loaded fully into
memory first.
"""

import logging
import warnings
from dataclasses import dataclass
from io import BytesIO

from fastapi import UploadFile
from PIL import Image, UnidentifiedImageError

from api.core.errors import AppError

logger = logging.getLogger(__name__)

READ_CHUNK_BYTES = 64 * 1024
ALLOWED_IMAGE_TYPES = {
    "image/jpeg": "JPEG",
    "image/png": "PNG",
    "image/webp": "WEBP",
}
INVALID_IMAGE_MESSAGE = (
    "Upload a clear JPEG, PNG, or WebP image smaller than the allowed size."
)


@dataclass(frozen=True, slots=True)
class ValidatedImage:
    """Decoded image bytes and the verified MIME type."""

    data: bytes
    content_type: str
    width: int
    height: int


def _invalid_image() -> AppError:
    return AppError(
        code="invalid_image",
        message=INVALID_IMAGE_MESSAGE,
        status_code=422,
    )


async def _read_limited(upload: UploadFile, max_bytes: int) -> bytes:
    """Read at most ``max_bytes`` plus one byte, then reject oversize uploads."""
    chunks = bytearray()
    try:
        while True:
            chunk = await upload.read(READ_CHUNK_BYTES)
            if not chunk:
                break
            chunks.extend(chunk)
            if len(chunks) > max_bytes:
                raise _invalid_image()
    except OSError as exc:
        logger.warning("Image upload read failed type=%s", type(exc).__name__)
        raise _invalid_image() from exc
    finally:
        await upload.close()
    return bytes(chunks)


def validate_image(
    *,
    data: bytes,
    declared_content_type: str | None,
    max_pixels: int,
) -> ValidatedImage:
    """Verify that bytes decode as an allowed image and match the declared MIME type."""
    content_type = (declared_content_type or "").split(";", 1)[0].strip().lower()
    expected_format = ALLOWED_IMAGE_TYPES.get(content_type)
    if expected_format is None:
        raise _invalid_image()
    if not data:
        raise _invalid_image()

    try:
        with warnings.catch_warnings():
            warnings.simplefilter("error", Image.DecompressionBombWarning)
            with Image.open(BytesIO(data)) as image:
                if image.format != expected_format:
                    raise _invalid_image()
                if image.width <= 0 or image.height <= 0:
                    raise _invalid_image()
                if image.width * image.height > max_pixels:
                    raise _invalid_image()
                width, height = image.width, image.height
                image.verify()

        # ``verify`` checks the header/integrity but does not fully decode pixel data. Re-open and
        # load so truncated or corrupt images are rejected before spending an AI request.
        with warnings.catch_warnings():
            warnings.simplefilter("error", Image.DecompressionBombWarning)
            with Image.open(BytesIO(data)) as image:
                image.load()
    except AppError:
        raise
    except (
        UnidentifiedImageError,
        Image.DecompressionBombError,
        Image.DecompressionBombWarning,
        OSError,
        SyntaxError,
        ValueError,
    ) as exc:
        logger.info("Rejected invalid image type=%s", type(exc).__name__)
        raise _invalid_image() from exc

    return ValidatedImage(
        data=data,
        content_type=content_type,
        width=width,
        height=height,
    )


async def validate_upload(
    upload: UploadFile,
    *,
    max_bytes: int,
    max_pixels: int,
) -> ValidatedImage:
    """Read an upload with a hard byte cap and validate its decoded content."""
    declared_size = getattr(upload, "size", None)
    if declared_size is not None and declared_size > max_bytes:
        await upload.close()
        raise _invalid_image()
    if declared_size == 0:
        await upload.close()
        raise _invalid_image()

    data = await _read_limited(upload, max_bytes)
    return validate_image(
        data=data,
        declared_content_type=upload.content_type,
        max_pixels=max_pixels,
    )
