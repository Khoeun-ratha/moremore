from fastapi import APIRouter, Depends

from app.core.dependencies import get_current_user, get_db
from app.db.store import Store
from app.schemas.review import ReviewCreate, ReviewOut
from app.services.review_service import list_reviews, upsert_review

router = APIRouter(tags=["reviews"])


@router.get("/courses/{course_id}/reviews", response_model=list[ReviewOut])
def get_course_reviews(course_id: int, db: Store = Depends(get_db), _user: dict = Depends(get_current_user)):
    return list_reviews(db, course_id)


@router.put("/courses/{course_id}/reviews/me", response_model=ReviewOut)
def put_my_review(
    course_id: int, data: ReviewCreate, db: Store = Depends(get_db), user: dict = Depends(get_current_user)
):
    return upsert_review(db, course_id=course_id, user_id=user["id"], rating=data.rating, comment=data.comment)
