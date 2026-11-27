import os

# Must be set before app.core.config is imported anywhere. By default tests run
# against the in-memory document store and a fake Firebase Auth. With the
# Firebase emulators running (`firebase emulators:start --only auth,firestore
# --project demo-moremore`), set USE_FIREBASE_EMULATORS=1 to run the very same
# suite against real Firestore + Firebase Auth behaviour. Never the live project.
USE_EMULATORS = os.environ.get("USE_FIREBASE_EMULATORS") == "1"
EMULATOR_PROJECT = "demo-moremore"
if USE_EMULATORS:
    os.environ.setdefault("FIRESTORE_EMULATOR_HOST", "127.0.0.1:8085")
    os.environ.setdefault("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    os.environ["FIREBASE_PROJECT_ID"] = EMULATOR_PROJECT
    os.environ["DATA_BACKEND"] = "firestore"
else:
    os.environ["DATA_BACKEND"] = "memory"
os.environ["FIREBASE_STORAGE_BUCKET"] = ""

import pytest  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

import httpx  # noqa: E402

from app.core.auth_provider import FakeAuthProvider, FirebaseAuthProvider, set_auth_provider  # noqa: E402
from app.core.config import settings  # noqa: E402
from app.core.limiter import limiter  # noqa: E402
from app.db.store import FirestoreStore, MemoryStore, set_store  # noqa: E402
from app.models import USERS  # noqa: E402

_store = FirestoreStore() if USE_EMULATORS else MemoryStore()
_auth = FirebaseAuthProvider() if USE_EMULATORS else FakeAuthProvider()
set_store(_store)
set_auth_provider(_auth)


def _reset_backends() -> None:
    if USE_EMULATORS:
        fs, au = os.environ["FIRESTORE_EMULATOR_HOST"], os.environ["FIREBASE_AUTH_EMULATOR_HOST"]
        httpx.delete(f"http://{fs}/emulator/v1/projects/{EMULATOR_PROJECT}/databases/(default)/documents")
        httpx.delete(f"http://{au}/emulator/v1/projects/{EMULATOR_PROJECT}/accounts")
    else:
        _store.reset()
        _auth.reset()


@pytest.fixture
def store():
    return _store


@pytest.fixture
def engine():
    """Old name kept so tests that only need "the database" keep reading naturally."""
    return _store


@pytest.fixture(autouse=True)
def _clean_store():
    if USE_EMULATORS:
        _reset_backends()
    yield
    _reset_backends()


@pytest.fixture(autouse=True)
def _reset_rate_limiter():
    limiter.reset()
    yield


@pytest.fixture(scope="session", autouse=True)
def _isolate_media_root(tmp_path_factory):
    # app.main mounts StaticFiles(directory=settings.MEDIA_ROOT) once at import time, so the
    # media root must be fixed for the whole test session rather than per-test.
    media_root = tmp_path_factory.mktemp("media_root")
    for sub in ("videos", "pdfs", "images"):
        (media_root / sub).mkdir()
    settings.MEDIA_ROOT = str(media_root)
    yield media_root


@pytest.fixture
def client():
    from app.main import app

    with TestClient(app) as test_client:
        yield test_client


def _phone_for(email: str) -> str:
    """Deterministic, unique-enough fake phone number for a given test email."""
    return f"+1{abs(hash(email)) % 10_000_000_000:010d}"


def _register_and_login(client: TestClient, email: str, password: str = "Password123!") -> dict:
    client.post(
        "/api/v1/auth/register",
        json={"email": email, "phone": _phone_for(email), "password": password, "full_name": "Test User"},
    )
    resp = client.post(
        "/api/v1/auth/login",
        data={"username": email, "password": password},
    )
    tokens = resp.json()
    return {"Authorization": f"Bearer {tokens['access_token']}"}


@pytest.fixture
def user_headers(client):
    return _register_and_login(client, "user@example.com")


def _become(client, email: str, role):
    user = _store.where(USERS, email=email)[0]
    _store.update(USERS, user["id"], {"role": role.value})
    resp = client.post("/api/v1/auth/login", data={"username": email, "password": "Password123!"})
    return {"Authorization": f"Bearer {resp.json()['access_token']}"}


@pytest.fixture
def admin_headers(client):
    from app.models.user import UserRole

    _register_and_login(client, "admin@example.com")
    return _become(client, "admin@example.com", UserRole.admin)


@pytest.fixture
def super_admin_headers(client):
    from app.models.user import UserRole

    _register_and_login(client, "superadmin@example.com")
    return _become(client, "superadmin@example.com", UserRole.super_admin)
