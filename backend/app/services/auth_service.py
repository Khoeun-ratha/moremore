"""Accounts: Firebase Auth checks passwords and issues the access token (a
Firebase ID token); Firestore holds the profile, role, and the backend's own
rotating refresh tokens.

Why our own refresh token instead of Firebase's: Firebase can only revoke
*every* session of a user at once, but logout here revokes just the current
device's session, and refresh rotates the token (a reused one is rejected).
On refresh the backend mints a fresh ID token via a Firebase custom token.
"""

import hashlib
import secrets
from datetime import timedelta

from app.core.auth_provider import get_auth_provider
from app.core.config import settings
from app.core.exceptions import AppError
from app.db.store import Store, utcnow
from app.models import PASSWORD_RESETS, SESSIONS, USERS
from app.models.user import UserRole
from app.schemas.auth import TokenPair
from app.schemas.user import MeUpdate, UserCreate
from app.services.sms_service import send_password_reset_sms


def _hash_token(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def find_user_by(db: Store, **equals) -> dict | None:
    matches = db.where(USERS, **equals)
    return matches[0] if matches else None


def register_user(db: Store, data: UserCreate, role: UserRole = UserRole.user) -> dict:
    existing = find_user_by(db, email=data.email) or find_user_by(db, phone=data.phone)
    if existing:
        if existing["email"] == data.email:
            raise AppError(409, "Email already registered")
        raise AppError(409, "Phone number already registered")

    user_id = db.next_id(USERS)
    auth = get_auth_provider()
    auth.create_user(str(user_id), data.email, data.password, data.full_name)

    user = {
        "id": user_id,
        "email": data.email,
        "phone": data.phone,
        "full_name": data.full_name,
        "gender": None,
        "avatar_url": None,
        "role": role.value,
        "is_active": True,
        "created_at": utcnow(),
    }
    try:
        db.create(USERS, user_id, user)
    except Exception:
        # Don't leave an orphaned login behind if the profile write fails.
        auth.delete_user(str(user_id))
        raise
    return user


def authenticate_user(db: Store, identifier: str, password: str) -> tuple[dict, str]:
    """`identifier` may be either the user's email or phone number.

    Returns the user and a fresh Firebase ID token.
    """
    user = find_user_by(db, email=identifier) or find_user_by(db, phone=identifier)
    if user is None:
        raise AppError(401, "Incorrect email/phone or password")
    id_token = get_auth_provider().sign_in(user["email"], password)
    if not user.get("is_active", True):
        raise AppError(403, "Account is disabled")
    return user, id_token


def _new_session(db: Store, user_id: int) -> str:
    refresh_token = secrets.token_urlsafe(48)
    db.set(
        SESSIONS,
        _hash_token(refresh_token),
        {
            "user_id": user_id,
            "expires_at": utcnow() + timedelta(days=settings.REFRESH_TOKEN_EXPIRE_DAYS),
            "revoked": False,
            "created_at": utcnow(),
        },
    )
    return refresh_token


def issue_token_pair(db: Store, user: dict, id_token: str) -> TokenPair:
    return TokenPair(access_token=id_token, refresh_token=_new_session(db, user["id"]))


def refresh_access_token(db: Store, refresh_token: str) -> TokenPair:
    key = _hash_token(refresh_token)
    stored = db.get(SESSIONS, key)
    if stored is None or stored["revoked"] or stored["expires_at"] < utcnow():
        raise AppError(401, "Refresh token is invalid or expired")

    user = db.get(USERS, stored["user_id"])
    if user is None or not user.get("is_active", True):
        raise AppError(401, "User not found or inactive")

    # rotate: revoke the used refresh token and issue a new pair
    db.update(SESSIONS, key, {"revoked": True})
    id_token = get_auth_provider().mint_id_token(str(user["id"]))
    return issue_token_pair(db, user, id_token)


def revoke_refresh_token(db: Store, refresh_token: str) -> None:
    key = _hash_token(refresh_token)
    if db.get(SESSIONS, key) is not None:
        db.update(SESSIONS, key, {"revoked": True})


def revoke_all_sessions(db: Store, user_id: int) -> None:
    db.delete_where(SESSIONS, user_id=user_id)
    get_auth_provider().revoke_sessions(str(user_id))


def _generate_otp() -> str:
    return f"{secrets.randbelow(1_000_000):06d}"


def _reset_key(user_id: int, code: str) -> str:
    # Scoped to the user so two users can never collide on the same short OTP.
    return _hash_token(f"{user_id}:{code}")


def request_password_reset(db: Store, phone: str) -> str | None:
    """Always succeeds silently — doesn't reveal whether the phone is registered.

    Returns the OTP only when no real SMS provider is configured, so the API
    caller can surface it directly (e.g. in the app UI) for local/dev testing
    instead of requiring access to the server log.
    """
    user = find_user_by(db, phone=phone)
    if user is None:
        return None

    code = _generate_otp()
    db.set(
        PASSWORD_RESETS,
        _reset_key(user["id"], code),
        {
            "user_id": user["id"],
            "expires_at": utcnow() + timedelta(minutes=settings.PASSWORD_RESET_TOKEN_EXPIRE_MINUTES),
            "used": False,
            "created_at": utcnow(),
        },
    )
    send_password_reset_sms(user["phone"], code)
    return None if settings.SMS_WEBHOOK_URL else code


def _find_valid_reset_token(db: Store, phone: str, code: str) -> tuple[dict, str] | None:
    user = find_user_by(db, phone=phone)
    if user is None:
        return None
    key = _reset_key(user["id"], code)
    stored = db.get(PASSWORD_RESETS, key)
    if stored is None or stored["used"] or stored["expires_at"] < utcnow():
        return None
    return user, key


def verify_reset_code(db: Store, phone: str, code: str) -> None:
    if _find_valid_reset_token(db, phone, code) is None:
        raise AppError(400, "This reset code is invalid or has expired")


def reset_password(db: Store, phone: str, code: str, new_password: str) -> None:
    result = _find_valid_reset_token(db, phone, code)
    if result is None:
        raise AppError(400, "This reset code is invalid or has expired")
    user, key = result

    get_auth_provider().update_user(str(user["id"]), password=new_password)
    db.update(PASSWORD_RESETS, key, {"used": True})
    # A password reset means any existing session may be compromised or forgotten;
    # force re-login everywhere rather than leaving old refresh tokens usable.
    revoke_all_sessions(db, user["id"])


def change_password(db: Store, user: dict, current_password: str, new_password: str) -> None:
    auth = get_auth_provider()
    try:
        auth.sign_in(user["email"], current_password)
    except AppError as exc:
        if exc.status_code == 401:
            raise AppError(401, "Current password is incorrect") from exc
        raise
    auth.update_user(str(user["id"]), password=new_password)


def admin_set_password(db: Store, user: dict, new_password: str) -> None:
    """Admin-initiated password reset — no current-password check, since the
    admin isn't the account owner. Revokes existing sessions like every other
    password change, since the old password may have been compromised.
    """
    get_auth_provider().update_user(str(user["id"]), password=new_password)
    revoke_all_sessions(db, user["id"])


def update_profile(db: Store, user: dict, data: MeUpdate) -> dict:
    updates = data.model_dump(exclude_unset=True, mode="json")

    new_email = updates.get("email")
    if new_email is not None and new_email != user["email"]:
        if find_user_by(db, email=new_email):
            raise AppError(409, "Email already registered")

    new_phone = updates.get("phone")
    if new_phone is not None and new_phone != user["phone"]:
        if find_user_by(db, phone=new_phone):
            raise AppError(409, "Phone number already registered")

    sync_auth_profile(user, updates)
    if updates:
        db.update(USERS, user["id"], updates)
    user.update(updates)
    return user


def sync_auth_profile(user: dict, updates: dict) -> None:
    """Mirror the fields Firebase Auth also keeps (email, name, disabled)."""
    kwargs = {}
    if "email" in updates and updates["email"] != user["email"]:
        kwargs["email"] = updates["email"]
    if "full_name" in updates and updates["full_name"] != user["full_name"]:
        kwargs["display_name"] = updates["full_name"]
    if "is_active" in updates and updates["is_active"] != user.get("is_active", True):
        kwargs["disabled"] = not updates["is_active"]
    if kwargs:
        get_auth_provider().update_user(str(user["id"]), **kwargs)


def update_avatar(db: Store, user: dict, avatar_url: str) -> dict:
    db.update(USERS, user["id"], {"avatar_url": avatar_url})
    user["avatar_url"] = avatar_url
    return user
