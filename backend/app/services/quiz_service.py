from app.core.exceptions import AppError
from app.db.store import Store, utcnow
from app.models import QUIZ_ATTEMPTS
from app.schemas.quiz import AnswerResult, QuizResult, QuizSubmission
from app.services.catalog_service import correct_choice_id, get_lesson, get_quiz, sorted_questions
from app.services.progress_service import ensure_lesson_unlocked, mark_lesson_complete


def grade(questions: list[dict], answers_by_question: dict[int, int]) -> tuple[list[AnswerResult], int]:
    results: list[AnswerResult] = []
    score = 0
    for question in questions:
        correct = correct_choice_id(question)
        if correct is None:
            raise AppError(500, f"Question {question['id']} has no correct choice configured")

        selected = answers_by_question.get(question["id"])
        if selected is not None and selected not in {c["id"] for c in question["choices"]}:
            raise AppError(400, f"Choice {selected} does not belong to question {question['id']}")

        is_correct = selected == correct
        score += is_correct
        results.append(
            AnswerResult(
                question_id=question["id"], selected_choice_id=selected, correct_choice_id=correct, is_correct=is_correct
            )
        )
    return results, score


def submit_quiz(db: Store, user_id: int, quiz_id: int, submission: QuizSubmission) -> QuizResult:
    quiz = get_quiz(db, quiz_id)
    questions = sorted_questions(quiz)
    if not questions:
        raise AppError(400, "Quiz has no questions")
    lesson = get_lesson(db, quiz["lesson_id"])
    ensure_lesson_unlocked(db, user_id=user_id, lesson=lesson)

    results, score = grade(questions, {a.question_id: a.choice_id for a in submission.answers})
    total = len(questions)
    percentage = round((score / total) * 100, 2)
    passed = percentage >= quiz["passing_score"]

    attempt_id = db.next_id(QUIZ_ATTEMPTS)
    submitted_at = utcnow()
    db.create(
        QUIZ_ATTEMPTS,
        attempt_id,
        {
            "id": attempt_id,
            "user_id": user_id,
            "quiz_id": quiz_id,
            "score": score,
            "total": total,
            "passed": passed,
            "submitted_at": submitted_at,
            "answers": [
                {"question_id": r.question_id, "selected_choice_id": r.selected_choice_id, "is_correct": r.is_correct}
                for r in results
            ],
        },
    )

    if passed:
        mark_lesson_complete(db, user_id=user_id, lesson=lesson)

    return QuizResult(
        attempt_id=attempt_id,
        score=score,
        total=total,
        percentage=percentage,
        passed=passed,
        submitted_at=submitted_at,
        answers=results,
    )


def list_attempts(db: Store, user_id: int, quiz_id: int) -> list[dict]:
    attempts = db.where(QUIZ_ATTEMPTS, user_id=user_id, quiz_id=quiz_id)
    return sorted(attempts, key=lambda a: (a["submitted_at"], a["id"]), reverse=True)


def get_attempt_detail(db: Store, user_id: int, attempt_id: int) -> QuizResult:
    attempt = db.get(QUIZ_ATTEMPTS, attempt_id)
    if attempt is None or attempt["user_id"] != user_id:
        raise AppError(404, "Quiz attempt not found")

    quiz = get_quiz(db, attempt["quiz_id"])
    correct_by_question = {
        q["id"]: correct for q in quiz.get("questions", []) if (correct := correct_choice_id(q)) is not None
    }
    # Answers to questions an admin has since replaced are gone; show what remains rather
    # than failing to open the attempt at all.
    answers = [
        AnswerResult(
            question_id=a["question_id"],
            selected_choice_id=a["selected_choice_id"],
            correct_choice_id=correct_by_question[a["question_id"]],
            is_correct=a["is_correct"],
        )
        for a in attempt.get("answers", [])
        if a["question_id"] in correct_by_question
    ]
    return QuizResult(
        attempt_id=attempt["id"],
        score=attempt["score"],
        total=attempt["total"],
        percentage=round((attempt["score"] / attempt["total"]) * 100, 2),
        passed=attempt["passed"],
        submitted_at=attempt["submitted_at"],
        answers=answers,
    )
