"""One-time copy of the old PostgreSQL (or MySQL) database into Firebase.

* Accounts go to Firebase Authentication with their existing bcrypt password
  hashes, so everyone keeps their current password; uid = str(old user id).
* Everything else goes to Firestore, keeping every integer id, so all
  relationships (and any ids the apps have cached) stay valid.
* Sessions and password-reset codes aren't copied: people just log in again.
* Avatars pointing at local /media files are cleared (those files only existed
  on the old server's disk). Course covers under /media/images ship with the
  backend, so they keep working.

Refuses to run if Firestore already has users, so it can't clobber live data
(pass --force to merge anyway, e.g. to re-run after a partial failure).

Run from backend/, with the venv active and Firebase configured in .env:
    pip install -r requirements-migrate.txt
    python migrate_to_firebase.py --source "postgresql://user:pass@host/db?sslmode=require"
The source URL may instead come from the MIGRATE_SOURCE_URL environment variable.
"""

import argparse
import os
import sys
from datetime import datetime, timezone

from firebase_admin import auth, firestore
from sqlalchemy import create_engine, text

from app.core.firebase import get_app
from app.models import (
    CERTIFICATES,
    CHOICES,
    COURSES,
    FEEDBACK,
    GAME_ATTEMPTS,
    LESSON_PROGRESS,
    LESSONS,
    QUESTIONS,
    QUIZ_ATTEMPTS,
    QUIZZES,
    REVIEWS,
    USERS,
)
from app.services.progress_service import certificate_key, progress_key
from app.services.review_service import review_key

BATCH = 400


def _utc(value):
    if isinstance(value, datetime) and value.tzinfo is None:
        return value.replace(tzinfo=timezone.utc)
    return value


def _enum(value):
    # Old enum columns may come back as "UserRole.admin"-style names or raw values.
    return value.split(".")[-1] if isinstance(value, str) else value


def rows(conn, table: str) -> list[dict]:
    return [{k: _utc(v) for k, v in dict(r._mapping).items()} for r in conn.execute(text(f"SELECT * FROM {table}"))]


class Writer:
    def __init__(self, db):
        self.db, self.batch, self.pending = db, db.batch(), 0

    def set(self, coll: str, doc_id, data: dict):
        self.batch.set(self.db.collection(coll).document(str(doc_id)), data)
        self.pending += 1
        if self.pending >= BATCH:
            self.flush()

    def flush(self):
        if self.pending:
            self.batch.commit()
        self.batch, self.pending = self.db.batch(), 0


def migrate(source_url: str, force: bool) -> None:
    app = get_app()
    db = firestore.client(app)
    if not force and any(True for _ in db.collection(USERS).limit(1).stream()):
        sys.exit("Firestore already has users - refusing to overwrite live data (use --force to merge).")

    engine = create_engine(source_url)
    with engine.connect() as conn:
        users = rows(conn, "users")
        courses = rows(conn, "courses")
        lessons = rows(conn, "lessons")
        quizzes = rows(conn, "quizzes")
        questions = rows(conn, "questions")
        choices = rows(conn, "choices")
        attempts = rows(conn, "quiz_attempts")
        attempt_answers = rows(conn, "quiz_attempt_answers")
        progress = rows(conn, "lesson_progress")
        certificates = rows(conn, "certificates")
        reviews = rows(conn, "course_reviews")
        feedback = rows(conn, "feedback")
        games = rows(conn, "game_attempts")

    # ---- Firebase Authentication -------------------------------------------
    records = [
        auth.ImportUserRecord(
            uid=str(u["id"]),
            email=u["email"],
            display_name=u["full_name"] or None,
            password_hash=u["hashed_password"].encode(),
            disabled=not u["is_active"],
            email_verified=False,
        )
        for u in users
    ]
    imported_failures = 0
    for start in range(0, len(records), 1000):
        result = auth.import_users(records[start : start + 1000], hash_alg=auth.UserImportHash.bcrypt(), app=app)
        for err in result.errors:
            imported_failures += 1
            print(f"  ! auth import failed for {records[start + err.index].email}: {err.reason}")
    print(f"auth users              {len(records) - imported_failures:>6} imported")

    # ---- Firestore -----------------------------------------------------------
    w = Writer(db)
    for u in users:
        avatar = u.get("avatar_url")
        w.set(USERS, u["id"], {
            "id": u["id"], "email": u["email"], "phone": u.get("phone"), "full_name": u["full_name"],
            "gender": _enum(u.get("gender")), "avatar_url": None if (avatar or "").startswith("/media/") else avatar,
            "role": _enum(u["role"]), "is_active": bool(u["is_active"]), "created_at": u["created_at"],
        })

    for c in courses:
        w.set(COURSES, c["id"], {k: c[k] for k in (
            "id", "title", "description", "category", "level", "cover_image_url", "created_by", "created_at", "updated_at"
        )})

    quiz_by_lesson = {q["lesson_id"]: q for q in quizzes}
    lesson_course = {l["id"]: l["course_id"] for l in lessons}
    for l in lessons:
        quiz = quiz_by_lesson.get(l["id"])
        w.set(LESSONS, l["id"], {
            **{k: l[k] for k in ("id", "course_id", "title", "order_index", "content", "video_url", "file_url", "created_at")},
            "quiz_id": quiz["id"] if quiz else None,
        })

    choices_by_question: dict[int, list[dict]] = {}
    for ch in sorted(choices, key=lambda c: c["id"]):
        choices_by_question.setdefault(ch["question_id"], []).append(
            {"id": ch["id"], "text": ch["text"], "is_correct": bool(ch["is_correct"])}
        )
    questions_by_quiz: dict[int, list[dict]] = {}
    for qn in sorted(questions, key=lambda q: (q["order_index"], q["id"])):
        questions_by_quiz.setdefault(qn["quiz_id"], []).append({
            "id": qn["id"], "text": qn["text"], "order_index": qn["order_index"],
            "choices": choices_by_question.get(qn["id"], []),
        })
    for q in quizzes:
        w.set(QUIZZES, q["id"], {
            "id": q["id"], "lesson_id": q["lesson_id"], "course_id": lesson_course.get(q["lesson_id"]),
            "title": q["title"], "passing_score": q["passing_score"], "questions": questions_by_quiz.get(q["id"], []),
        })

    answers_by_attempt: dict[int, list[dict]] = {}
    for a in attempt_answers:
        answers_by_attempt.setdefault(a["attempt_id"], []).append({
            "question_id": a["question_id"], "selected_choice_id": a["selected_choice_id"],
            "is_correct": bool(a["is_correct"]),
        })
    for a in attempts:
        w.set(QUIZ_ATTEMPTS, a["id"], {
            **{k: a[k] for k in ("id", "user_id", "quiz_id", "score", "total", "submitted_at")},
            "passed": bool(a["passed"]), "answers": answers_by_attempt.get(a["id"], []),
        })

    for p in progress:
        w.set(LESSON_PROGRESS, progress_key(p["user_id"], p["lesson_id"]), {
            "user_id": p["user_id"], "lesson_id": p["lesson_id"], "course_id": lesson_course.get(p["lesson_id"]),
            "completed": bool(p["completed"]), "completed_at": p["completed_at"],
        })
    for c in certificates:
        w.set(CERTIFICATES, certificate_key(c["user_id"], c["course_id"]),
              {k: c[k] for k in ("id", "user_id", "course_id", "certificate_number", "issued_at")})
    for r in reviews:
        w.set(REVIEWS, review_key(r["course_id"], r["user_id"]),
              {k: r[k] for k in ("id", "course_id", "user_id", "rating", "comment", "created_at", "updated_at")})
    for f in feedback:
        w.set(FEEDBACK, f["id"], {
            **{k: f[k] for k in ("id", "user_id", "subject", "message", "created_at")},
            "type": _enum(f["type"]), "status": _enum(f["status"]),
        })
    for g in games:
        w.set(GAME_ATTEMPTS, g["id"], {k: g[k] for k in ("id", "user_id", "course_id", "score", "total", "submitted_at")})

    # Id counters continue after the copied ids.
    for coll, items in {
        USERS: users, COURSES: courses, LESSONS: lessons, QUIZZES: quizzes, QUESTIONS: questions,
        CHOICES: choices, QUIZ_ATTEMPTS: attempts, CERTIFICATES: certificates, REVIEWS: reviews,
        FEEDBACK: feedback, GAME_ATTEMPTS: games,
    }.items():
        w.set("_counters", coll, {"value": max((i["id"] for i in items), default=0)})
    w.flush()

    for name, items in [
        ("users", users), ("courses", courses), ("lessons", lessons), ("quizzes", quizzes),
        ("questions", questions), ("choices", choices), ("quiz_attempts", attempts),
        ("lesson_progress", progress), ("certificates", certificates), ("reviews", reviews),
        ("feedback", feedback), ("game_attempts", games),
    ]:
        print(f"{name:<24}{len(items):>6} copied")
    print("Done.")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--source", default=os.environ.get("MIGRATE_SOURCE_URL"))
    parser.add_argument("--force", action="store_true", help="merge into a Firestore that already has users")
    args = parser.parse_args()
    if not args.source:
        parser.error("--source (or MIGRATE_SOURCE_URL) is required")
    migrate(args.source, args.force)


if __name__ == "__main__":
    main()
