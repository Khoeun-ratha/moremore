"""Extension point for future AI-driven recommendations and adaptive quizzes.

Current implementation is a simple heuristic:
  1. never recommend a course the learner has already started (it's already on
     their Home screen under "Enrolled") or finished;
  2. prefer courses in categories they've engaged with;
  3. top up from the rest of the catalog, best-rated (then newest) first, so a
     learner who has explored one small category still gets a full row.
Swap the body of `get_recommendations` for a model-backed ranking later without
touching callers.
"""

from app.db.store import Store
from app.models import COURSES, LESSON_PROGRESS
from app.services.review_service import get_rating_map


def get_recommendations(db: Store, user_id: int, limit: int = 5) -> list[dict]:
    courses = {c["id"]: c for c in db.all(COURSES)}
    started_ids = {
        p["course_id"] for p in db.where(LESSON_PROGRESS, user_id=user_id) if p.get("course_id") in courses
    }
    categories = {courses[cid]["category"] for cid in started_ids}
    ratings = get_rating_map(db)

    def rank(course: dict):
        avg, count = ratings.get(course["id"], (0.0, 0))
        return (
            course["category"] in categories,  # engaged categories first
            avg,
            count,
            course["created_at"],
            course["id"],
        )

    candidates = [c for c in courses.values() if c["id"] not in started_ids]
    candidates.sort(key=rank, reverse=True)
    return candidates[:limit]
