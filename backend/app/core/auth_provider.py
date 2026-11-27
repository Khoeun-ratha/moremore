"""Account credentials live in Firebase Authentication.

Firebase Auth owns the password (hashing, brute-force protection, disabling)
and issues the access token — a Firebase ID token the backend verifies on every
request. Profile data and the role stay in Firestore (`users/{id}`), and the
Firebase uid is simply ``str(user id)``, so the two are linked without a lookup.

``FakeAuthProvider`` is an in-process stand-in for tests and credential-less
local demos.
"""

from __future__ import annotations

import os
import secrets
import threading
from typing import Protocol

import httpx

from app.core.config import settings
from app.core.exceptions import AppError

_IDENTITY_TOOLKIT = "https://identitytoolkit.googleapis.com/v1"


class AuthProvider(Protocol):
    def create_user(self, uid: str, email: str, password: str, display_name: str) -> None: ...
    def sign_in(self, email: str, password: str) -> str: ...
    def mint_id_token(self, uid: str) -> str: ...
    def verify_id_token(self, token: str) -> str: ...
    def update_user(
        self, uid: str, *, email: str | None = None, password: str | None = None,
        disabled: bool | None = None, display_name: str | None = None,
    ) -> None: ...
    def delete_user(self, uid: str) -> None: ...
    def revoke_sessions(self, uid: str) -> None: ...


class FirebaseAuthProvider:
    def __init__(self) -> None:
        from firebase_admin import auth

        from app.core.firebase import get_app

        self._auth = auth
        self._app = get_app()

    def _rest(self, method: str, payload: dict) -> dict:
        emulator = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST")
        base = f"http://{emulator}/identitytoolkit.googleapis.com/v1" if emulator else _IDENTITY_TOOLKIT
        api_key = settings.FIREBASE_WEB_API_KEY or ("emulator" if emulator else "")
        if not api_key:
            raise AppError(500, "FIREBASE_WEB_API_KEY is not configured")
        resp = httpx.post(
            f"{base}/accounts:{method}",
            params={"key": api_key},
            json={**payload, "returnSecureToken": True},
            timeout=15,
        )
        body = resp.json()
        if resp.status_code != 200:
            code = (body.get("error") or {}).get("message", "")
            if code.startswith(("INVALID_LOGIN_CREDENTIALS", "EMAIL_NOT_FOUND", "INVALID_PASSWORD", "INVALID_EMAIL")):
                raise AppError(401, "Incorrect email/phone or password")
            if code.startswith("USER_DISABLED"):
                raise AppError(403, "Account is disabled")
            if code.startswith("TOO_MANY_ATTEMPTS_TRY_LATER"):
                raise AppError(429, "Too many attempts. Please try again later")
            if code.startswith(("OPERATION_NOT_ALLOWED", "PASSWORD_LOGIN_DISABLED")):
                raise AppError(503, "Email/Password sign-in is disabled in Firebase Authentication")
            if code.startswith(("API_KEY_INVALID", "API key not valid")):
                raise AppError(500, "FIREBASE_WEB_API_KEY is invalid for this Firebase project")
            raise AppError(502, f"Authentication service error ({code or resp.status_code})")
        return body

    def create_user(self, uid, email, password, display_name):
        try:
            self._auth.create_user(
                uid=uid, email=email, password=password, display_name=display_name or None, app=self._app
            )
        except self._auth.EmailAlreadyExistsError as exc:
            raise AppError(409, "Email already registered") from exc

    def sign_in(self, email, password):
        return self._rest("signInWithPassword", {"email": email, "password": password})["idToken"]

    def mint_id_token(self, uid):
        custom = self._auth.create_custom_token(uid, app=self._app)
        if isinstance(custom, bytes):
            custom = custom.decode()
        return self._rest("signInWithCustomToken", {"token": custom})["idToken"]

    def verify_id_token(self, token):
        try:
            return self._auth.verify_id_token(token, app=self._app, clock_skew_seconds=10)["uid"]
        except Exception as exc:  # expired, malformed, wrong project, revoked...
            raise AppError(401, "Could not validate credentials") from exc

    def update_user(self, uid, *, email=None, password=None, disabled=None, display_name=None):
        kwargs = {}
        if email is not None:
            kwargs["email"] = email
        if password is not None:
            kwargs["password"] = password
        if disabled is not None:
            kwargs["disabled"] = disabled
        if display_name is not None:
            kwargs["display_name"] = display_name or None
        if not kwargs:
            return
        try:
            self._auth.update_user(uid, app=self._app, **kwargs)
        except self._auth.EmailAlreadyExistsError as exc:
            raise AppError(409, "Email already registered") from exc

    def delete_user(self, uid):
        try:
            self._auth.delete_user(uid, app=self._app)
        except self._auth.UserNotFoundError:
            pass

    def revoke_sessions(self, uid):
        try:
            self._auth.revoke_refresh_tokens(uid, app=self._app)
        except self._auth.UserNotFoundError:
            pass


class FakeAuthProvider:
    def __init__(self) -> None:
        self._users: dict[str, dict] = {}
        self._tokens: dict[str, str] = {}
        self._lock = threading.Lock()

    def reset(self) -> None:
        with self._lock:
            self._users.clear()
            self._tokens.clear()

    def password_of(self, uid: str) -> str:
        return self._users[uid]["password"]

    def create_user(self, uid, email, password, display_name):
        with self._lock:
            if any(u["email"] == email for u in self._users.values()):
                raise AppError(409, "Email already registered")
            self._users[uid] = {"email": email, "password": password, "disabled": False}

    def _issue(self, uid: str) -> str:
        token = f"fake-id-token.{secrets.token_urlsafe(16)}"
        self._tokens[token] = uid
        return token

    def sign_in(self, email, password):
        with self._lock:
            uid = next((k for k, u in self._users.items() if u["email"] == email), None)
            if uid is None or self._users[uid]["password"] != password:
                raise AppError(401, "Incorrect email/phone or password")
            if self._users[uid]["disabled"]:
                raise AppError(403, "Account is disabled")
            return self._issue(uid)

    def mint_id_token(self, uid):
        with self._lock:
            return self._issue(uid)

    def verify_id_token(self, token):
        with self._lock:
            uid = self._tokens.get(token)
        if uid is None:
            raise AppError(401, "Could not validate credentials")
        return uid

    def update_user(self, uid, *, email=None, password=None, disabled=None, display_name=None):
        with self._lock:
            user = self._users.get(uid)
            if user is None:
                return
            if email is not None:
                user["email"] = email
            if password is not None:
                user["password"] = password
            if disabled is not None:
                user["disabled"] = disabled

    def delete_user(self, uid):
        with self._lock:
            self._users.pop(uid, None)
            self._tokens = {t: u for t, u in self._tokens.items() if u != uid}

    def revoke_sessions(self, uid):
        pass


_provider: AuthProvider | None = None
_provider_lock = threading.Lock()


def get_auth_provider() -> AuthProvider:
    global _provider
    if _provider is None:
        with _provider_lock:
            if _provider is None:
                _provider = FakeAuthProvider() if settings.DATA_BACKEND == "memory" else FirebaseAuthProvider()
    return _provider


def set_auth_provider(provider: AuthProvider) -> None:
    global _provider
    _provider = provider
