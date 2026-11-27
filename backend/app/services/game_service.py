import random

from app.core.exceptions import AppError
from app.db.store import Store, utcnow
from app.models import COURSES, GAME_ATTEMPTS, QUIZZES, USERS
from app.schemas.game import GameAttemptAdminOut, GameResult, GameSubmission, LeaderboardEntryOut
from app.services.catalog_service import sorted_questions
from app.services.quiz_service import grade


def _questions(db: Store, course_id: int | None) -> list[dict]:
    quizzes = db.where(QUIZZES, course_id=course_id) if course_id is not None else db.all(QUIZZES)
    return [q for quiz in quizzes for q in sorted_questions(quiz)]


def get_random_questions(db: Store, course_id: int | None, count: int) -> list[dict]:
    all_questions = _questions(db, course_id)
    if not all_questions:
        detail = "No quiz questions available for this course yet" if course_id else "No quiz questions available yet"
        raise AppError(404, detail)
    return random.sample(all_questions, min(count, len(all_questions)))


def submit_game(db: Store, user_id: int, course_id: int | None, submission: GameSubmission) -> GameResult:
    if not submission.answers:
        raise AppError(400, "Submit at least one answer")

    question_ids = [a.question_id for a in submission.answers]
    by_id = {q["id"]: q for q in _questions(db, None)}
    if any(qid not in by_id for qid in question_ids):
        raise AppError(400, "One or more questions are invalid")

    ordered = [by_id[qid] for qid in dict.fromkeys(question_ids)]
    results, score = grade(ordered, {a.question_id: a.choice_id for a in submission.answers})
    total = len(results)

    attempt_id = db.next_id(GAME_ATTEMPTS)
    submitted_at = utcnow()
    db.create(
        GAME_ATTEMPTS,
        attempt_id,
        {
            "id": attempt_id,
            "user_id": user_id,
            "course_id": course_id,
            "score": score,
            "total": total,
            "submitted_at": submitted_at,
        },
    )

    rank = next((e.rank for e in _rank_all_players(db) if e.user_id == user_id), None)
    return GameResult(
        score=score,
        total=total,
        percentage=round((score / total) * 100, 2),
        submitted_at=submitted_at,
        answers=results,
        rank=rank,
    )


def _sort_key(attempt: dict):
    return (-(attempt["score"] / attempt["total"]), -attempt["score"], attempt["submitted_at"])


def _rank_all_players(db: Store) -> list[LeaderboardEntryOut]:
    """Every player's single best Quick Challenge round, ranked by score
    percentage — ties broken by the higher raw score, then whoever set it first."""
    users = {u["id"]: u for u in db.all(USERS)}
    best: dict[int, dict] = {}
    for attempt in db.all(GAME_ATTEMPTS):
        if attempt["total"] <= 0 or attempt["user_id"] not in users:
            continue
        current = best.get(attempt["user_id"])
        if current is None or _sort_key(attempt) < _sort_key(current):
            best[attempt["user_id"]] = attempt

    ranked = sorted(best.values(), key=_sort_key)
    return [
        LeaderboardEntryOut(
            rank=i + 1,
            user_id=a["user_id"],
            full_name=users[a["user_id"]]["full_name"],
            score=a["score"],
            total=a["total"],
            percentage=round((a["score"] / a["total"]) * 100, 2),
            achieved_at=a["submitted_at"],
        )
        for i, a in enumerate(ranked)
    ]


def get_leaderboard(db: Store, limit: int = 20) -> list[LeaderboardEntryOut]:
    return _rank_all_players(db)[:limit]


def list_my_attempts(db: Store, user_id: int, limit: int = 20) -> list[dict]:
    attempts = db.where(GAME_ATTEMPTS, user_id=user_id)
    return sorted(attempts, key=lambda a: (a["submitted_at"], a["id"]), reverse=True)[:limit]


def list_game_attempts_admin(
    db: Store, page: int = 1, page_size: int = 20, q: str | None = None
) -> tuple[list[GameAttemptAdminOut], int]:
    users = {u["id"]: u for u in db.all(USERS)}
    courses = {c["id"]: c for c in db.all(COURSES)}
    rows = [a for a in db.all(GAME_ATTEMPTS) if a["user_id"] in users]
    if q:
        needle = q.lower()
        rows = [
            a for a in rows
            if needle in users[a["user_id"]]["full_name"].lower() or needle in users[a["user_id"]]["email"].lower()
        ]
    rows.sort(key=lambda a: (a["submitted_at"], a["id"]), reverse=True)
    total = len(rows)
    page_rows = rows[(page - 1) * page_size : page * page_size]

    items = [
        GameAttemptAdminOut(
            id=a["id"],
            user_id=a["user_id"],
            user_full_name=users[a["user_id"]]["full_name"],
            user_email=users[a["user_id"]]["email"],
            course_id=a["course_id"],
            course_title=courses[a["course_id"]]["title"] if a["course_id"] in courses else None,
            score=a["score"],
            total=a["total"],
            percentage=round((a["score"] / a["total"]) * 100, 2) if a["total"] else 0.0,
            submitted_at=a["submitted_at"],
        )
        for a in page_rows
    ]
    return items, total


def delete_game_attempt_admin(db: Store, attempt_id: int) -> None:
    if db.get(GAME_ATTEMPTS, attempt_id) is None:
        raise AppError(404, "Game attempt not found")
    db.delete(GAME_ATTEMPTS, attempt_id)
