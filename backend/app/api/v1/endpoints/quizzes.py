from fastapi import APIRouter, Depends

from app.core.dependencies import get_current_user, get_db, require_admin
from app.core.exceptions import AppError
from app.db.store import Store
from app.models import LESSONS, QUIZZES
from app.schemas.quiz import (
    QuizAttemptOut,
    QuizCreate,
    QuizOut,
    QuizOutWithAnswers,
    QuizResult,
    QuizSubmission,
)
from app.services import catalog_service
from app.services.quiz_service import get_attempt_detail, list_attempts, submit_quiz

router = APIRouter(tags=["quizzes"])


@router.get("/lessons/{lesson_id}/quiz", response_model=QuizOutWithAnswers)
def get_lesson_quiz(lesson_id: int, db: Store = Depends(get_db), _user: dict = Depends(get_current_user)):
    """Includes which choice is correct so the app can show instant
    per-question feedback, matching the Quick Challenge practice game."""
    lesson = db.get(LESSONS, lesson_id)
    quiz = db.get(QUIZZES, lesson["quiz_id"]) if lesson and lesson.get("quiz_id") is not None else None
    if quiz is None:
        raise AppError(404, "This lesson has no quiz")
    return catalog_service.quiz_view(quiz)


@router.get("/quizzes/{quiz_id}/full", response_model=QuizOutWithAnswers)
def get_quiz_with_answers(quiz_id: int, db: Store = Depends(get_db), _admin: dict = Depends(require_admin)):
    """Admin-only view exposing which choice is correct, for pre-filling the edit form."""
    return catalog_service.quiz_view(catalog_service.get_quiz(db, quiz_id))


@router.post("/lessons/{lesson_id}/quiz", response_model=QuizOut, status_code=201)
def create_lesson_quiz(
    lesson_id: int, data: QuizCreate, db: Store = Depends(get_db), _admin: dict = Depends(require_admin)
):
    return catalog_service.quiz_view(catalog_service.create_quiz(db, lesson_id, data))


@router.patch("/quizzes/{quiz_id}", response_model=QuizOut)
def update_quiz(quiz_id: int, data: QuizCreate, db: Store = Depends(get_db), _admin: dict = Depends(require_admin)):
    """Full replace of a quiz's title/passing score/questions/choices."""
    return catalog_service.quiz_view(catalog_service.replace_quiz(db, quiz_id, data))


@router.delete("/quizzes/{quiz_id}", status_code=204)
def delete_quiz(quiz_id: int, db: Store = Depends(get_db), _admin: dict = Depends(require_admin)):
    catalog_service.delete_quiz(db, quiz_id)


@router.post("/quizzes/{quiz_id}/submit", response_model=QuizResult)
def submit_quiz_answers(
    quiz_id: int,
    submission: QuizSubmission,
    db: Store = Depends(get_db),
    user: dict = Depends(get_current_user),
):
    return submit_quiz(db, user_id=user["id"], quiz_id=quiz_id, submission=submission)


@router.get("/quizzes/{quiz_id}/attempts", response_model=list[QuizAttemptOut])
def quiz_attempt_history(quiz_id: int, db: Store = Depends(get_db), user: dict = Depends(get_current_user)):
    return list_attempts(db, user["id"], quiz_id)


@router.get("/quizzes/attempts/{attempt_id}", response_model=QuizResult)
def quiz_attempt_detail(attempt_id: int, db: Store = Depends(get_db), user: dict = Depends(get_current_user)):
    """Lets a learner review the full question-by-question detail of a past attempt."""
    return get_attempt_detail(db, user_id=user["id"], attempt_id=attempt_id)
