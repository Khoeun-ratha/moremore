import enum


class FeedbackType(str, enum.Enum):
    feedback = "feedback"
    lesson_suggestion = "lesson_suggestion"


class FeedbackStatus(str, enum.Enum):
    new = "new"
    reviewed = "reviewed"
    dismissed = "dismissed"
