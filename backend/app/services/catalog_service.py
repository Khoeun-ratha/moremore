"""Courses, lessons and quizzes, plus the cascades SQL foreign keys used to do."""

from app.core.exceptions import AppError
from app.db.store import Store, utcnow
from app.models import (
    CERTIFICATES,
    CHOICES,
    COURSES,
    GAME_ATTEMPTS,
    LESSON_PROGRESS,
    LESSONS,
    QUESTIONS,
    QUIZ_ATTEMPTS,
    QUIZZES,
    REVIEWS,
)
from app.schemas.quiz import QuizCreate


def get_course(db: Store, course_id: int) -> dict:
    course = db.get(COURSES, course_id)
    if course is None:
        raise AppError(404, "Course not found")
    return course


def get_lesson(db: Store, lesson_id: int) -> dict:
    lesson = db.get(LESSONS, lesson_id)
    if lesson is None:
        raise AppError(404, "Lesson not found")
    return lesson


def get_quiz(db: Store, quiz_id: int) -> dict:
    quiz = db.get(QUIZZES, quiz_id)
    if quiz is None:
        raise AppError(404, "Quiz not found")
    return quiz


def sort_lessons(lessons: list[dict]) -> list[dict]:
    # id breaks order_index ties so "the lesson before this one" (sequential unlock) is well-defined.
    return sorted(lessons, key=lambda l: (l.get("order_index", 0), l["id"]))


def course_lessons(db: Store, course_id: int) -> list[dict]:
    return sort_lessons(db.where(LESSONS, course_id=course_id))


def lessons_by_course(db: Store) -> dict[int, list[dict]]:
    grouped: dict[int, list[dict]] = {}
    for lesson in db.all(LESSONS):
        grouped.setdefault(lesson["course_id"], []).append(lesson)
    return {cid: sort_lessons(items) for cid, items in grouped.items()}


def sorted_questions(quiz: dict) -> list[dict]:
    return sorted(quiz.get("questions", []), key=lambda q: (q.get("order_index", 0), q["id"]))


def quiz_view(quiz: dict) -> dict:
    """The quiz with questions in display order — what the Quiz*Out schemas expect."""
    return {**quiz, "questions": sorted_questions(quiz)}


def correct_choice_id(question: dict) -> int | None:
    return next((c["id"] for c in question["choices"] if c["is_correct"]), None)


# ---- writes -----------------------------------------------------------------


def create_course(db: Store, data: dict, created_by: int) -> dict:
    course_id = db.next_id(COURSES)
    now = utcnow()
    course = {**data, "id": course_id, "created_by": created_by, "created_at": now, "updated_at": now}
    db.create(COURSES, course_id, course)
    return course


def update_course(db: Store, course_id: int, updates: dict) -> dict:
    course = get_course(db, course_id)
    updates = {**updates, "updated_at": utcnow()}
    db.update(COURSES, course_id, updates)
    course.update(updates)
    return course


def create_lesson(db: Store, course_id: int, data: dict) -> dict:
    get_course(db, course_id)
    lesson_id = db.next_id(LESSONS)
    lesson = {**data, "id": lesson_id, "course_id": course_id, "quiz_id": None, "created_at": utcnow()}
    db.create(LESSONS, lesson_id, lesson)
    return lesson


def _build_questions(db: Store, data: QuizCreate) -> list[dict]:
    return [
        {
            "id": db.next_id(QUESTIONS),
            "text": q.text,
            "order_index": q.order_index,
            "choices": [{"id": db.next_id(CHOICES), "text": c.text, "is_correct": c.is_correct} for c in q.choices],
        }
        for q in data.questions
    ]


def create_quiz(db: Store, lesson_id: int, data: QuizCreate) -> dict:
    lesson = get_lesson(db, lesson_id)
    if lesson.get("quiz_id") is not None:
        raise AppError(409, "This lesson already has a quiz")
    quiz_id = db.next_id(QUIZZES)
    quiz = {
        "id": quiz_id,
        "lesson_id": lesson_id,
        "course_id": lesson["course_id"],
        "title": data.title,
        "passing_score": data.passing_score,
        "questions": _build_questions(db, data),
    }
    db.create(QUIZZES, quiz_id, quiz)
    db.update(LESSONS, lesson_id, {"quiz_id": quiz_id})
    return quiz


def replace_quiz(db: Store, quiz_id: int, data: QuizCreate) -> dict:
    """Full replace of title/passing score/questions. Past attempts keep their
    score; their answers to replaced questions are simply no longer shown."""
    quiz = get_quiz(db, quiz_id)
    updates = {"title": data.title, "passing_score": data.passing_score, "questions": _build_questions(db, data)}
    db.update(QUIZZES, quiz_id, updates)
    quiz.update(updates)
    return quiz


def delete_quiz(db: Store, quiz_id: int) -> None:
    quiz = get_quiz(db, quiz_id)
    db.delete_where(QUIZ_ATTEMPTS, quiz_id=quiz_id)
    db.delete(QUIZZES, quiz_id)
    if db.get(LESSONS, quiz["lesson_id"]) is not None:
        db.update(LESSONS, quiz["lesson_id"], {"quiz_id": None})


def delete_lesson(db: Store, lesson_id: int) -> None:
    lesson = get_lesson(db, lesson_id)
    if lesson.get("quiz_id") is not None:
        delete_quiz(db, lesson["quiz_id"])
    db.delete_where(LESSON_PROGRESS, lesson_id=lesson_id)
    db.delete(LESSONS, lesson_id)


def delete_course(db: Store, course_id: int) -> None:
    get_course(db, course_id)
    for lesson in db.where(LESSONS, course_id=course_id):
        delete_lesson(db, lesson["id"])
    db.delete_where(CERTIFICATES, course_id=course_id)
    db.delete_where(REVIEWS, course_id=course_id)
    db.delete_where(GAME_ATTEMPTS, course_id=course_id)
    db.delete(COURSES, course_id)
