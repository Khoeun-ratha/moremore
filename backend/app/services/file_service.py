import mimetypes
import uuid
from io import BytesIO
from pathlib import Path
from urllib.parse import quote

import cloudinary
import cloudinary.uploader
from fastapi import UploadFile

from app.core.config import settings
from app.core.exceptions import AppError

ALLOWED_EXTENSIONS: dict[str, set[str]] = {
    "video": {".mp4", ".mov", ".m4v", ".webm"},
    "pdf": {".pdf"},
    "image": {".jpg", ".jpeg", ".png", ".webp"},
}

SUBDIR_BY_KIND: dict[str, str] = {
    "video": "videos",
    "pdf": "pdfs",
    "image": "images",
}

# Cloudinary calls anything that isn't image/video a "raw" resource.
RESOURCE_TYPE_BY_KIND: dict[str, str] = {
    "video": "video",
    "pdf": "raw",
    "image": "image",
}


def _read_validated(kind: str, upload_file: UploadFile) -> tuple[BytesIO, int, str]:
    if kind not in ALLOWED_EXTENSIONS:
        raise AppError(400, f"Unsupported kind '{kind}'. Must be one of {list(ALLOWED_EXTENSIONS)}")

    extension = Path(upload_file.filename or "").suffix.lower()
    if extension not in ALLOWED_EXTENSIONS[kind]:
        raise AppError(400, f"File extension '{extension}' not allowed for kind '{kind}'")

    max_bytes = settings.MAX_UPLOAD_SIZE_MB * 1024 * 1024
    buffer = BytesIO()
    size = 0
    while chunk := upload_file.file.read(1024 * 1024):
        size += len(chunk)
        if size > max_bytes:
            raise AppError(413, f"File exceeds max upload size of {settings.MAX_UPLOAD_SIZE_MB}MB")
        buffer.write(chunk)

    if size == 0:
        raise AppError(400, "Uploaded file is empty")
    buffer.seek(0)
    return buffer, size, extension


def upload_to_firebase(buffer: BytesIO, kind: str, extension: str) -> str:
    """Stores the file in the project's Cloud Storage bucket and returns a
    permanent download URL. The URL carries a Firebase download token, so it
    works without making the bucket public or opening the Storage rules."""
    from firebase_admin import storage

    from app.core.firebase import get_app

    bucket = storage.bucket(settings.FIREBASE_STORAGE_BUCKET, app=get_app())
    path = f"moremore/{SUBDIR_BY_KIND[kind]}/{uuid.uuid4().hex}{extension}"
    token = uuid.uuid4().hex
    blob = bucket.blob(path)
    blob.metadata = {"firebaseStorageDownloadTokens": token}
    content_type = mimetypes.guess_type(path)[0] or "application/octet-stream"
    blob.upload_from_file(buffer, content_type=content_type)
    return (
        f"https://firebasestorage.googleapis.com/v0/b/{bucket.name}/o/"
        f"{quote(path, safe='')}?alt=media&token={token}"
    )


def upload_to_cloudinary(buffer: BytesIO, kind: str) -> str:
    cloudinary.config(
        cloud_name=settings.CLOUDINARY_CLOUD_NAME,
        api_key=settings.CLOUDINARY_API_KEY,
        api_secret=settings.CLOUDINARY_API_SECRET,
        secure=True,
    )
    result = cloudinary.uploader.upload_large(
        buffer,
        resource_type=RESOURCE_TYPE_BY_KIND[kind],
        folder=f"moremore/{SUBDIR_BY_KIND[kind]}",
        public_id=uuid.uuid4().hex,
    )
    return result["secure_url"]


def save_upload(kind: str, upload_file: UploadFile) -> tuple[str, int]:
    """Uploads to Firebase Storage when a bucket is configured, else Cloudinary
    (Render's free web service has no persistent disk, so never local disk)."""
    buffer, size, extension = _read_validated(kind, upload_file)
    if settings.FIREBASE_STORAGE_BUCKET:
        return upload_to_firebase(buffer, kind, extension), size
    if not (settings.CLOUDINARY_CLOUD_NAME and settings.CLOUDINARY_API_KEY and settings.CLOUDINARY_API_SECRET):
        raise AppError(503, "File storage is not configured: set FIREBASE_STORAGE_BUCKET or the CLOUDINARY_* settings")
    return upload_to_cloudinary(buffer, kind), size
