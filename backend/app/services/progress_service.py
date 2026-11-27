from app.core.exceptions import AppError
from app.db.store import AlreadyExists, Store, utcnow
from app.models import CERTIFICATES, COURSES, LESSON_PROGRESS
from app.models.certificate import generate_certificate_number
from app.schemas.progress import CourseProgressOut, OverallProgressOut
from app.services.catalog_service import course_lessons, get_course, lessons_by_course


def progress_key(user_id: int, lesson_id: int) -> str:
    return f"{user_id}_{lesson_id}"


def certificate_key(user_id: int, course_id: int) -> str:
    return f"{user_id}_{course_id}"


def completed_lesson_ids(db: Store, user_id: int) -> set[int]:
    return {p["lesson_id"] for p in db.where(LESSON_PROGRESS, user_id=user_id) if p.get("completed")}


def ensure_lesson_unlocked(db: Store, user_id: int, lesson: dict) -> None:
    """Lessons unlock in order: a lesson can be completed (or its quiz taken) only once every
    lesson before it in the course is complete. Re-doing an already-completed lesson is always
    allowed. Mirrors the lock icons in the mobile app, which alone could be bypassed via the API."""
    completed = completed_lesson_ids(db, user_id)
    if lesson["id"] in completed:
        return
    for earlier in course_lessons(db, lesson["course_id"]):
        if earlier["id"] == lesson["id"]:
            return
        if earlier["id"] not in completed:
            raise AppError(409, "Complete the previous lessons first")


def mark_lesson_complete(db: Store, user_id: int, lesson: dict) -> None:
    key = progress_key(user_id, lesson["id"])
    existing = db.get(LESSON_PROGRESS, key)
    if existing is None or not existing.get("completed"):
        # Keep the first completion date; retaking a passed quiz shouldn't move it.
        db.set(
            LESSON_PROGRESS,
            key,
            {
                "user_id": user_id,
                "lesson_id": lesson["id"],
                "course_id": lesson["course_id"],
                "completed": True,
                "completed_at": utcnow(),
            },
        )
    _maybe_issue_certificate(db, user_id=user_id, course_id=lesson["course_id"])


def _maybe_issue_certificate(db: Store, user_id: int, course_id: int) -> None:
    if db.get(COURSES, course_id) is None:
        return
    lessons = course_lessons(db, course_id)
    if not lessons:
        return
    completed = completed_lesson_ids(db, user_id)
    if any(lesson["id"] not in completed for lesson in lessons):
        return

    key = certificate_key(user_id, course_id)
    if db.get(CERTIFICATES, key) is not None:
        return
    try:
        # create() fails if a concurrent request already issued it — one per user per course.
        db.create(
            CERTIFICATES,
            key,
            {
                "id": db.next_id(CERTIFICATES),
                "user_id": user_id,
                "course_id": course_id,
                "certificate_number": generate_certificate_number(),
                "issued_at": utcnow(),
            },
        )
    except AlreadyExists:
        pass


def _course_progress(course: dict, lessons: list[dict], completed: set[int], cert_numbers: dict) -> CourseProgressOut:
    total = len(lessons)
    done = sum(1 for lesson in lessons if lesson["id"] in completed)
    return CourseProgressOut(
        course_id=course["id"],
        course_title=course["title"],
        total_lessons=total,
        completed_lessons=done,
        percentage=round((done / total) * 100, 2) if total else 0.0,
        certificate_number=cert_numbers.get(course["id"]),
    )


def get_overall_progress(db: Store, user_id: int) -> OverallProgressOut:
    courses = sorted(db.all(COURSES), key=lambda c: c["id"])
    grouped = lessons_by_course(db)
    completed = completed_lesson_ids(db, user_id)
    cert_numbers = {c["course_id"]: c["certificate_number"] for c in db.where(CERTIFICATES, user_id=user_id)}

    items = [_course_progress(c, grouped.get(c["id"], []), completed, cert_numbers) for c in courses]
    total_lessons = sum(i.total_lessons for i in items)
    total_completed = sum(i.completed_lessons for i in items)
    overall = round((total_completed / total_lessons) * 100, 2) if total_lessons else 0.0
    return OverallProgressOut(courses=items, overall_percentage=overall)


def get_course_progress(db: Store, user_id: int, course_id: int) -> CourseProgressOut:
    course = get_course(db, course_id)
    cert = db.get(CERTIFICATES, certificate_key(user_id, course_id))
    cert_numbers = {course_id: cert["certificate_number"]} if cert else {}
    return _course_progress(course, course_lessons(db, course_id), completed_lesson_ids(db, user_id), cert_numbers)
