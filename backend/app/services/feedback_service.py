from app.core.exceptions import AppError
from app.db.store import Store, utcnow
from app.models import FEEDBACK, USERS
from app.models.feedback import FeedbackStatus, FeedbackType


def _newest_first(items: list[dict]) -> list[dict]:
    return sorted(items, key=lambda f: (f["created_at"], f["id"]), reverse=True)


def create_feedback(db: Store, user_id: int, type: FeedbackType, subject: str, message: str) -> dict:
    feedback_id = db.next_id(FEEDBACK)
    feedback = {
        "id": feedback_id,
        "user_id": user_id,
        "type": type.value,
        "subject": subject,
        "message": message,
        "status": FeedbackStatus.new.value,
        "created_at": utcnow(),
    }
    db.create(FEEDBACK, feedback_id, feedback)
    return feedback


def list_my_feedback(db: Store, user_id: int) -> list[dict]:
    return _newest_first(db.where(FEEDBACK, user_id=user_id))


def _attach_user(feedback: dict, user: dict) -> dict:
    return {**feedback, "user_full_name": user["full_name"], "user_email": user["email"]}


def list_feedback(
    db: Store,
    q: str | None = None,
    type: FeedbackType | None = None,
    status: FeedbackStatus | None = None,
    page: int = 1,
    page_size: int = 20,
) -> tuple[list[dict], int]:
    users = {u["id"]: u for u in db.all(USERS)}
    items = [_attach_user(f, users[f["user_id"]]) for f in db.all(FEEDBACK) if f["user_id"] in users]
    if type is not None:
        items = [f for f in items if f["type"] == type.value]
    if status is not None:
        items = [f for f in items if f["status"] == status.value]
    if q:
        needle = q.lower()
        items = [
            f for f in items
            if any(needle in f[k].lower() for k in ("subject", "message", "user_full_name", "user_email"))
        ]
    items = _newest_first(items)
    return items[(page - 1) * page_size : page * page_size], len(items)


def get_feedback(db: Store, feedback_id: int) -> dict:
    feedback = db.get(FEEDBACK, feedback_id)
    user = db.get(USERS, feedback["user_id"]) if feedback else None
    if feedback is None or user is None:
        raise AppError(404, "Feedback not found")
    return _attach_user(feedback, user)


def update_feedback_status(db: Store, feedback_id: int, status: FeedbackStatus) -> dict:
    get_feedback(db, feedback_id)
    db.update(FEEDBACK, feedback_id, {"status": status.value})
    return get_feedback(db, feedback_id)
