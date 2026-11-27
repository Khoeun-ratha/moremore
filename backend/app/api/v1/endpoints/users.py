from fastapi import APIRouter, Depends

from app.core.auth_provider import get_auth_provider
from app.core.dependencies import get_db, require_admin
from app.core.exceptions import AppError
from app.db.store import Store
from app.models import (
    CERTIFICATES,
    COURSES,
    FEEDBACK,
    GAME_ATTEMPTS,
    LESSON_PROGRESS,
    PASSWORD_RESETS,
    QUIZ_ATTEMPTS,
    REVIEWS,
    SESSIONS,
    USERS,
)
from app.models.user import ADMIN_TIER, UserRole
from app.schemas.progress import OverallProgressOut
from app.schemas.user import UserOut, UserPasswordReset, UserUpdate
from app.services.auth_service import admin_set_password, find_user_by, sync_auth_profile
from app.services.progress_service import get_overall_progress

router = APIRouter(prefix="/users", tags=["users"])


def _get_user(db: Store, user_id: int) -> dict:
    user = db.get(USERS, user_id)
    if user is None:
        raise AppError(404, "User not found")
    return user


def _require_super_admin_for_admin_target(admin: dict, target: dict) -> None:
    """Only a super admin may touch an existing admin/super-admin account.

    A regular admin keeps full access to plain user accounts, but can't edit,
    reset the password of, or delete another admin — that would let one
    admin account compromise or lock out another.
    """
    if target["role"] in ADMIN_TIER and admin["role"] != UserRole.super_admin.value:
        raise AppError(403, "Only a super admin can manage admin accounts")


@router.get("", response_model=list[UserOut])
def list_users(db: Store = Depends(get_db), _admin: dict = Depends(require_admin)):
    return sorted(db.all(USERS), key=lambda u: u["id"])


@router.get("/{user_id}", response_model=UserOut)
def get_user(user_id: int, db: Store = Depends(get_db), _admin: dict = Depends(require_admin)):
    return _get_user(db, user_id)


@router.patch("/{user_id}", response_model=UserOut)
def update_user(user_id: int, data: UserUpdate, db: Store = Depends(get_db), admin: dict = Depends(require_admin)):
    user = _get_user(db, user_id)
    updates = data.model_dump(exclude_unset=True, mode="json")

    role_change = "role" in updates and updates["role"] != user["role"]
    if role_change and admin["role"] != UserRole.super_admin.value:
        raise AppError(403, "Only a super admin can grant or revoke admin roles")
    _require_super_admin_for_admin_target(admin, user)

    new_email = updates.get("email")
    if new_email is not None and new_email != user["email"]:
        other = find_user_by(db, email=new_email)
        if other and other["id"] != user_id:
            raise AppError(409, "Email already registered")

    sync_auth_profile(user, updates)
    if updates:
        db.update(USERS, user_id, updates)
    user.update(updates)
    return user


@router.post("/{user_id}/reset-password", status_code=204)
def reset_user_password(
    user_id: int, data: UserPasswordReset, db: Store = Depends(get_db), admin: dict = Depends(require_admin)
):
    user = _get_user(db, user_id)
    _require_super_admin_for_admin_target(admin, user)
    admin_set_password(db, user, data.new_password)


@router.delete("/{user_id}", status_code=204)
def delete_user(user_id: int, db: Store = Depends(get_db), admin: dict = Depends(require_admin)):
    user = _get_user(db, user_id)
    _require_super_admin_for_admin_target(admin, user)
    if user["id"] == admin["id"]:
        raise AppError(400, "You can't delete your own account")

    # Courses outlive the admin who authored them: hand them to the admin doing the delete.
    for course in db.where(COURSES, created_by=user_id):
        db.update(COURSES, course["id"], {"created_by": admin["id"]})
    for coll in (
        SESSIONS, PASSWORD_RESETS, QUIZ_ATTEMPTS, LESSON_PROGRESS, CERTIFICATES, REVIEWS, FEEDBACK, GAME_ATTEMPTS
    ):
        db.delete_where(coll, user_id=user_id)
    db.delete(USERS, user_id)
    get_auth_provider().delete_user(str(user_id))


@router.get("/{user_id}/progress", response_model=OverallProgressOut)
def user_progress(user_id: int, db: Store = Depends(get_db), _admin: dict = Depends(require_admin)):
    _get_user(db, user_id)
    return get_overall_progress(db, user_id)
