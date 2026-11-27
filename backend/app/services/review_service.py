from app.db.store import Store, utcnow
from app.models import REVIEWS, USERS
from app.services.catalog_service import get_course


def review_key(course_id: int, user_id: int) -> str:
    return f"{course_id}_{user_id}"


def _with_reviewer(db: Store, reviews: list[dict]) -> list[dict]:
    users = db.get_many(USERS, {r["user_id"] for r in reviews})
    return [
        {**r, "reviewer_name": users[str(r["user_id"])]["full_name"]}
        for r in reviews
        if str(r["user_id"]) in users
    ]


def list_reviews(db: Store, course_id: int) -> list[dict]:
    reviews = sorted(db.where(REVIEWS, course_id=course_id), key=lambda r: (r["created_at"], r["id"]), reverse=True)
    return _with_reviewer(db, reviews)


def upsert_review(db: Store, course_id: int, user_id: int, rating: int, comment: str) -> dict:
    get_course(db, course_id)
    key = review_key(course_id, user_id)
    review = db.get(REVIEWS, key)
    now = utcnow()
    if review is None:
        review = {
            "id": db.next_id(REVIEWS),
            "course_id": course_id,
            "user_id": user_id,
            "created_at": now,
        }
    review.update({"rating": rating, "comment": comment, "updated_at": now})
    db.set(REVIEWS, key, review)
    return _with_reviewer(db, [review])[0]


def get_rating_map(db: Store, course_ids: list[int] | None = None) -> dict[int, tuple[float, int]]:
    """Maps course_id -> (average_rating, review_count). All courses when ids is None."""
    if course_ids is not None and len(course_ids) == 1:
        reviews = db.where(REVIEWS, course_id=course_ids[0])
    else:
        wanted = set(course_ids) if course_ids is not None else None
        reviews = [r for r in db.all(REVIEWS) if wanted is None or r["course_id"] in wanted]

    sums: dict[int, list[int]] = {}
    for r in reviews:
        sums.setdefault(r["course_id"], []).append(r["rating"])
    return {cid: (round(sum(v) / len(v), 2), len(v)) for cid, v in sums.items()}
