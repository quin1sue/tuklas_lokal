"""Offline tests for upload image validation."""

import asyncio
from io import BytesIO

import pytest
from fastapi import UploadFile
from PIL import Image

from api.core.errors import AppError
from api.services.image_validation import validate_image, validate_upload


def _image_bytes(
    *, image_format: str = "PNG", size: tuple[int, int] = (4, 3)
) -> bytes:
    buffer = BytesIO()
    Image.new("RGB", size, "white").save(buffer, format=image_format)
    return buffer.getvalue()


def _assert_invalid(error: pytest.ExceptionInfo[AppError]) -> None:
    assert error.value.code == "invalid_image"
    assert error.value.status_code == 422


@pytest.mark.parametrize(
    ("image_format", "mime_type"),
    [
        ("JPEG", "image/jpeg"),
        ("PNG", "image/png"),
        ("WEBP", "image/webp"),
    ],
)
def test_supported_image_formats_are_decoded(
    image_format: str, mime_type: str
) -> None:
    data = _image_bytes(image_format=image_format)

    result = validate_image(
        data=data,
        declared_content_type=mime_type,
        max_pixels=1_000,
    )

    assert result.data == data
    assert result.content_type == mime_type
    assert (result.width, result.height) == (4, 3)


def test_empty_image_is_rejected() -> None:
    with pytest.raises(AppError) as exc_info:
        validate_image(
            data=b"",
            declared_content_type="image/png",
            max_pixels=1_000,
        )

    _assert_invalid(exc_info)


def test_unsupported_mime_type_is_rejected_before_decoding() -> None:
    with pytest.raises(AppError) as exc_info:
        validate_image(
            data=_image_bytes(image_format="GIF"),
            declared_content_type="image/gif",
            max_pixels=1_000,
        )

    _assert_invalid(exc_info)


def test_corrupt_image_data_is_rejected() -> None:
    with pytest.raises(AppError) as exc_info:
        validate_image(
            data=b"this is not an image",
            declared_content_type="image/png",
            max_pixels=1_000,
        )

    _assert_invalid(exc_info)


def test_declared_type_must_match_decoded_format() -> None:
    with pytest.raises(AppError) as exc_info:
        validate_image(
            data=_image_bytes(),
            declared_content_type="image/jpeg",
            max_pixels=1_000,
        )

    _assert_invalid(exc_info)


def test_image_above_pixel_limit_is_rejected() -> None:
    with pytest.raises(AppError) as exc_info:
        validate_image(
            data=_image_bytes(size=(10, 10)),
            declared_content_type="image/png",
            max_pixels=50,
        )

    _assert_invalid(exc_info)


def test_upload_is_rejected_when_declared_size_exceeds_limit() -> None:
    upload = UploadFile(
        file=BytesIO(_image_bytes()),
        filename="place.png",
        size=100,
        headers={"content-type": "image/png"},
    )

    async def run() -> None:
        await validate_upload(upload, max_bytes=50, max_pixels=1_000)

    with pytest.raises(AppError) as exc_info:
        asyncio.run(run())

    _assert_invalid(exc_info)


def test_upload_is_read_and_validated_within_limit() -> None:
    data = _image_bytes()
    upload = UploadFile(
        file=BytesIO(data),
        filename="place.png",
        size=len(data),
        headers={"content-type": "image/png"},
    )

    result = asyncio.run(
        validate_upload(upload, max_bytes=len(data), max_pixels=1_000)
    )

    assert result.data == data
    assert result.content_type == "image/png"
