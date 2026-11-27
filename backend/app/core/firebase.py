"""Lazily initialises the Firebase Admin SDK from settings, once per process."""

import json
import os
import threading

import firebase_admin
from firebase_admin import credentials

from app.core.config import settings

_lock = threading.Lock()
_app: firebase_admin.App | None = None


def using_emulators() -> bool:
    return bool(os.environ.get("FIRESTORE_EMULATOR_HOST") or os.environ.get("FIREBASE_AUTH_EMULATOR_HOST"))


class _EmulatorCredential(credentials.Base):
    """The local emulators accept any caller, so no real key is needed."""

    def get_credential(self):
        from google.auth.credentials import AnonymousCredentials

        return AnonymousCredentials()


def get_app() -> firebase_admin.App:
    global _app
    if _app is not None:
        return _app
    with _lock:
        if _app is not None:
            return _app
        if using_emulators():
            cred = _EmulatorCredential()
        elif settings.FIREBASE_CREDENTIALS_JSON.strip():
            cred = credentials.Certificate(json.loads(settings.FIREBASE_CREDENTIALS_JSON))
        elif settings.FIREBASE_CREDENTIALS_PATH.strip():
            cred = credentials.Certificate(settings.FIREBASE_CREDENTIALS_PATH)
        else:
            cred = credentials.ApplicationDefault()
        options = {"projectId": settings.FIREBASE_PROJECT_ID}
        if settings.FIREBASE_STORAGE_BUCKET:
            options["storageBucket"] = settings.FIREBASE_STORAGE_BUCKET
        _app = firebase_admin.initialize_app(cred, options)
        return _app
