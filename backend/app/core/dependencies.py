from fastapi import Depends
from fastapi.security import OAuth2PasswordBearer

from app.core.auth_provider import get_auth_provider
from app.core.exceptions import AppError
from app.db.store import Store, get_db
from app.models import USERS
from app.models.user import ADMIN_TIER, UserRole

oauth2_scheme = OAuth2PasswordBearer(tokenUrl="api/v1/auth/login")

__all__ = ["get_db", "get_current_user", "require_admin", "require_super_admin"]


def get_current_user(token: str = Depends(oauth2_scheme), db: Store = Depends(get_db)) -> dict:
    """Verifies the Firebase ID token and loads the user's Firestore profile.

    The role is read from Firestore on every request (not from token claims),
    so promoting/demoting or disabling an account takes effect immediately.
    """
    uid = get_auth_provider().verify_id_token(token)
    user = db.get(USERS, uid)
    if user is None or not user.get("is_active", True):
        raise AppError(401, "User not found or inactive")
    return user


def require_admin(user: dict = Depends(get_current_user)) -> dict:
    if user["role"] not in ADMIN_TIER:
        raise AppError(403, "Admin privileges required")
    return user


def require_super_admin(user: dict = Depends(get_current_user)) -> dict:
    if user["role"] != UserRole.super_admin.value:
        raise AppError(403, "Super admin privileges required")
    return user
