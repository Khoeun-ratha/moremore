"""Firestore collection names and the enums stored in documents.

Layout (every entity keeps an integer ``id`` field; see app/db/store.py):

    users/{id}                     profile + role (credentials live in Firebase Auth, uid = str(id))
    sessions/{sha256(token)}       backend refresh tokens {user_id, expires_at, revoked}
    password_resets/{sha256(...)}  SMS reset codes {user_id, expires_at, used}
    courses/{id}
    lessons/{id}                   {course_id, ..., quiz_id | None}
    quizzes/{id}                   {lesson_id, title, passing_score, questions: [{id, text, order_index,
                                                                             choices: [{id, text, is_correct}]}]}
    quiz_attempts/{id}             {user_id, quiz_id, ..., answers: [{question_id, selected_choice_id, is_correct}]}
    lesson_progress/{user}_{lesson}
    certificates/{user}_{course}   (deterministic key = one certificate per user per course)
    reviews/{course}_{user}        (deterministic key = one review per user per course)
    feedback/{id}
    game_attempts/{id}
"""

from app.models.feedback import FeedbackStatus, FeedbackType
from app.models.user import Gender, UserRole

USERS = "users"
SESSIONS = "sessions"
PASSWORD_RESETS = "password_resets"
COURSES = "courses"
LESSONS = "lessons"
QUIZZES = "quizzes"
QUIZ_ATTEMPTS = "quiz_attempts"
LESSON_PROGRESS = "lesson_progress"
CERTIFICATES = "certificates"
REVIEWS = "reviews"
FEEDBACK = "feedback"
GAME_ATTEMPTS = "game_attempts"
# Allocates question/choice ids (they live inside quiz documents).
QUESTIONS = "questions"
CHOICES = "choices"

__all__ = [
    "FeedbackStatus",
    "FeedbackType",
    "Gender",
    "UserRole",
]
