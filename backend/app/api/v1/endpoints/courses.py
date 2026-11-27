from fastapi import APIRouter, Depends, Query

from app.core.dependencies import get_current_user, get_db, require_admin
from app.db.store import Store
from app.models import COURSES
from app.schemas.common import Page
from app.schemas.course import CourseCreate, CourseDetailOut, CourseOut, CourseUpdate
from app.services import catalog_service
from app.services.recommendation_service import get_recommendations
from app.services.review_service import get_rating_map

router = APIRouter(prefix="/courses", tags=["courses"])


def _with_rating(course: dict, ratings: dict[int, tuple[float, int]]) -> CourseOut:
    avg, count = ratings.get(course["id"], (None, 0))
    return CourseOut.model_validate({**course, "average_rating": avg, "review_count": count})


@router.get("", response_model=Page)
def list_courses(
    q: str | None = Query(None, description="Search text against title/description"),
    category: str | None = None,
    page: int = Query(1, ge=1),
    page_size: int = Query(20, ge=1, le=100),
    db: Store = Depends(get_db),
    _user: dict = Depends(get_current_user),
):
    courses = db.where(COURSES, category=category) if category else db.all(COURSES)
    if q:
        needle = q.lower()
        courses = [c for c in courses if needle in c["title"].lower() or needle in c["description"].lower()]

    courses.sort(key=lambda c: (c["created_at"], c["id"]), reverse=True)
    items = courses[(page - 1) * page_size : page * page_size]
    ratings = get_rating_map(db, [c["id"] for c in items]) if items else {}
    return Page(items=[_with_rating(c, ratings) for c in items], total=len(courses), page=page, page_size=page_size)


@router.get("/recommended", response_model=list[CourseOut])
def recommended_courses(db: Store = Depends(get_db), user: dict = Depends(get_current_user)):
    courses = get_recommendations(db, user["id"])
    ratings = get_rating_map(db, [c["id"] for c in courses]) if courses else {}
    return [_with_rating(c, ratings) for c in courses]


@router.post("", response_model=CourseOut, status_code=201)
def create_course(data: CourseCreate, db: Store = Depends(get_db), admin: dict = Depends(require_admin)):
    return catalog_service.create_course(db, data.model_dump(), created_by=admin["id"])


@router.get("/{course_id}", response_model=CourseDetailOut)
def get_course(course_id: int, db: Store = Depends(get_db), _user: dict = Depends(get_current_user)):
    course = catalog_service.get_course(db, course_id)
    data = _with_rating(course, get_rating_map(db, [course_id])).model_dump()
    return CourseDetailOut(**data, lesson_count=len(catalog_service.course_lessons(db, course_id)))


@router.patch("/{course_id}", response_model=CourseOut)
def update_course(
    course_id: int, data: CourseUpdate, db: Store = Depends(get_db), _admin: dict = Depends(require_admin)
):
    return catalog_service.update_course(db, course_id, data.model_dump(exclude_unset=True))


@router.delete("/{course_id}", status_code=204)
def delete_course(course_id: int, db: Store = Depends(get_db), _admin: dict = Depends(require_admin)):
    catalog_service.delete_course(db, course_id)
