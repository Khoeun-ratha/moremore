from fastapi import APIRouter, Depends

from app.core.dependencies import get_current_user, get_db, require_admin
from app.core.exceptions import AppError
from app.db.store import Store
from app.models import LESSON_PROGRESS, LESSONS
from app.schemas.lesson import LessonCreate, LessonOut, LessonUpdate
from app.services import catalog_service
from app.services.progress_service import (
    completed_lesson_ids,
    ensure_lesson_unlocked,
    mark_lesson_complete,
    progress_key,
)

router = APIRouter(tags=["lessons"])


def _to_lesson_out(lesson: dict, completed: bool = False) -> LessonOut:
    return LessonOut.model_validate(
        {**lesson, "has_quiz": lesson.get("quiz_id") is not None, "completed": completed}
    )


@router.get("/courses/{course_id}/lessons", response_model=list[LessonOut])
def list_lessons(course_id: int, db: Store = Depends(get_db), user: dict = Depends(get_current_user)):
    catalog_service.get_course(db, course_id)
    lessons = catalog_service.course_lessons(db, course_id)
    completed = completed_lesson_ids(db, user["id"]) if lessons else set()
    return [_to_lesson_out(lesson, completed=lesson["id"] in completed) for lesson in lessons]


@router.post("/courses/{course_id}/lessons", response_model=LessonOut, status_code=201)
def create_lesson(
    course_id: int, data: LessonCreate, db: Store = Depends(get_db), _admin: dict = Depends(require_admin)
):
    return _to_lesson_out(catalog_service.create_lesson(db, course_id, data.model_dump()))


@router.get("/lessons/{lesson_id}", response_model=LessonOut)
def get_lesson(lesson_id: int, db: Store = Depends(get_db), user: dict = Depends(get_current_user)):
    lesson = catalog_service.get_lesson(db, lesson_id)
    progress = db.get(LESSON_PROGRESS, progress_key(user["id"], lesson_id))
    return _to_lesson_out(lesson, completed=bool(progress and progress.get("completed")))


@router.post("/lessons/{lesson_id}/complete", response_model=LessonOut)
def complete_lesson(lesson_id: int, db: Store = Depends(get_db), user: dict = Depends(get_current_user)):
    """Lets a learner self-mark a lesson done when it has no quiz to grade completion."""
    lesson = catalog_service.get_lesson(db, lesson_id)
    if lesson.get("quiz_id") is not None:
        raise AppError(409, "This lesson has a quiz — pass it to mark the lesson complete")
    ensure_lesson_unlocked(db, user_id=user["id"], lesson=lesson)

    mark_lesson_complete(db, user_id=user["id"], lesson=lesson)
    return _to_lesson_out(lesson, completed=True)


@router.patch("/lessons/{lesson_id}", response_model=LessonOut)
def update_lesson(
    lesson_id: int, data: LessonUpdate, db: Store = Depends(get_db), _admin: dict = Depends(require_admin)
):
    lesson = catalog_service.get_lesson(db, lesson_id)
    updates = data.model_dump(exclude_unset=True)
    if updates:
        db.update(LESSONS, lesson_id, updates)
    lesson.update(updates)
    return _to_lesson_out(lesson)


@router.delete("/lessons/{lesson_id}", status_code=204)
def delete_lesson(lesson_id: int, db: Store = Depends(get_db), _admin: dict = Depends(require_admin)):
    catalog_service.delete_lesson(db, lesson_id)
