import uuid
from io import BytesIO

from PIL import Image, ImageOps, UnidentifiedImageError

from app.core.config import settings

MAX_BYTES = 5 * 1024 * 1024
MAX_PIXELS = 50_000_000
MAX_SIDE = 1000


def save_photo(data: bytes) -> str:
    """Shrink a photo, store it as JPEG and return its file name."""
    try:
        with Image.open(BytesIO(data), formats=["JPEG", "PNG", "WEBP"]) as image:
            # A tiny file can claim to be huge and fill the memory when opened.
            if image.width * image.height > MAX_PIXELS:
                raise ValueError("photo has too many pixels")
            photo = ImageOps.exif_transpose(image).convert("RGBA")
    except (UnidentifiedImageError, OSError, SyntaxError, Image.DecompressionBombError) as error:
        raise ValueError("not a readable JPEG, PNG or WebP photo") from error

    photo.thumbnail((MAX_SIDE, MAX_SIDE))
    page = Image.new("RGB", photo.size, "white")
    page.paste(photo, mask=photo)
    name = f"{uuid.uuid4().hex}.jpg"
    page.save(settings.media_root / name, "JPEG", quality=82, optimize=True)
    return name


def delete_photo(name: str | None) -> None:
    if name:
        (settings.media_root / name).unlink(missing_ok=True)
