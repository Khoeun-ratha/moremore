import io


def test_non_admin_cannot_upload(client, user_headers):
    resp = client.post(
        "/api/v1/files/upload",
        params={"kind": "image"},
        files={"file": ("photo.png", io.BytesIO(b"fake-image-bytes"), "image/png")},
        headers=user_headers,
    )
    assert resp.status_code == 403


def test_upload_rejects_disallowed_extension(client, admin_headers):
    resp = client.post(
        "/api/v1/files/upload",
        params={"kind": "pdf"},
        files={"file": ("notes.exe", io.BytesIO(b"binary"), "application/octet-stream")},
        headers=admin_headers,
    )
    assert resp.status_code == 400


def test_upload_rejects_oversized_file(client, admin_headers, monkeypatch):
    from app.core import config as config_module

    monkeypatch.setattr(config_module.settings, "MAX_UPLOAD_SIZE_MB", 0.000001)

    resp = client.post(
        "/api/v1/files/upload",
        params={"kind": "image"},
        files={"file": ("photo.png", io.BytesIO(b"x" * 1024), "image/png")},
        headers=admin_headers,
    )
    assert resp.status_code == 413


def test_upload_image_succeeds(client, admin_headers, monkeypatch):
    """Uploads go to Firebase Storage (or Cloudinary when no bucket is set) —
    the real network call is mocked so tests don't depend on live credentials."""
    import app.services.file_service as file_service_module

    monkeypatch.setattr(file_service_module.settings, "FIREBASE_STORAGE_BUCKET", "demo.firebasestorage.app")
    monkeypatch.setattr(
        file_service_module,
        "upload_to_firebase",
        lambda buffer, kind, extension: f"https://firebasestorage.googleapis.com/v0/b/demo/o/fake{extension}",
    )

    resp = client.post(
        "/api/v1/files/upload",
        params={"kind": "image"},
        files={"file": ("photo.png", io.BytesIO(b"fake-image-bytes"), "image/png")},
        headers=admin_headers,
    )
    assert resp.status_code == 200
    body = resp.json()
    assert body["kind"] == "image"
    assert body["size_bytes"] == len(b"fake-image-bytes")
    assert body["url"] == "https://firebasestorage.googleapis.com/v0/b/demo/o/fake.png"


def test_upload_video_uses_video_resource_type(client, admin_headers, monkeypatch):
    import app.services.file_service as file_service_module

    captured_kwargs = {}

    def fake_upload_large(buffer, **kwargs):
        captured_kwargs.update(kwargs)
        return {"secure_url": "https://res.cloudinary.com/demo/video/upload/fake.mp4"}

    monkeypatch.setattr(file_service_module.cloudinary.uploader, "upload_large", fake_upload_large)
    _fake_cloudinary_settings(monkeypatch, file_service_module)

    video_bytes = b"0123456789" * 100
    resp = client.post(
        "/api/v1/files/upload",
        params={"kind": "video"},
        files={"file": ("clip.mp4", io.BytesIO(video_bytes), "video/mp4")},
        headers=admin_headers,
    )
    assert resp.status_code == 200
    body = resp.json()
    assert body["url"] == "https://res.cloudinary.com/demo/video/upload/fake.mp4"
    assert body["size_bytes"] == len(video_bytes)
    assert captured_kwargs["resource_type"] == "video"


def test_upload_pdf_uses_raw_resource_type(client, admin_headers, monkeypatch):
    import app.services.file_service as file_service_module

    captured_kwargs = {}

    def fake_upload_large(buffer, **kwargs):
        captured_kwargs.update(kwargs)
        return {"secure_url": "https://res.cloudinary.com/demo/raw/upload/fake.pdf"}

    monkeypatch.setattr(file_service_module.cloudinary.uploader, "upload_large", fake_upload_large)
    _fake_cloudinary_settings(monkeypatch, file_service_module)

    resp = client.post(
        "/api/v1/files/upload",
        params={"kind": "pdf"},
        files={"file": ("notes.pdf", io.BytesIO(b"%PDF-1.4 fake"), "application/pdf")},
        headers=admin_headers,
    )
    assert resp.status_code == 200
    assert captured_kwargs["resource_type"] == "raw"


def _fake_cloudinary_settings(monkeypatch, file_service_module):
    for name in ("CLOUDINARY_CLOUD_NAME", "CLOUDINARY_API_KEY", "CLOUDINARY_API_SECRET"):
        monkeypatch.setattr(file_service_module.settings, name, "test")


def test_upload_without_any_storage_configured_returns_clear_error(client, admin_headers, monkeypatch):
    import app.services.file_service as file_service_module

    for name in ("FIREBASE_STORAGE_BUCKET", "CLOUDINARY_CLOUD_NAME", "CLOUDINARY_API_KEY", "CLOUDINARY_API_SECRET"):
        monkeypatch.setattr(file_service_module.settings, name, "")

    resp = client.post(
        "/api/v1/files/upload",
        params={"kind": "image"},
        files={"file": ("cover.png", io.BytesIO(b"fake"), "image/png")},
        headers=admin_headers,
    )
    assert resp.status_code == 503
    assert "not configured" in resp.json()["error"]
