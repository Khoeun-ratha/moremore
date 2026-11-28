import '../models/lesson.dart';
import '../models/quiz.dart';
import 'firebase_db.dart';
import 'progress_api.dart';

class LessonsApi {
  Future<List<Lesson>> listForCourse(int courseId) async {
    await getDocOrThrow('courses', '$courseId', 'Course');
    final results = await Future.wait([
      courseLessons(courseId),
      completedLessonIds(),
    ]);
    final completed = results[1] as Set<int>;
    return [
      for (final l in results[0] as List<Map<String, dynamic>>)
        Lesson.fromJson(
          lessonJson(l, completed: completed.contains(asInt(l['id']))),
        ),
    ];
  }

  Future<Lesson> get(int id) async {
    final results = await Future.wait([
      getDocOrThrow('lessons', '$id', 'Lesson'),
      completedLessonIds(),
    ]);
    final completed = results[1] as Set<int>;
    return Lesson.fromJson(
      lessonJson(
        results[0] as Map<String, dynamic>,
        completed: completed.contains(id),
      ),
    );
  }

  /// Marks a quiz-less lesson complete. Lessons with a quiz can only be
  /// completed by passing that quiz.
  Future<Lesson> markComplete(int id) async {
    final lesson = await getDocOrThrow('lessons', '$id', 'Lesson');
    if (lesson['quiz_id'] != null) {
      throw const AppException('Pass this lesson\'s quiz to complete it');
    }
    final completed = await completedLessonIds();
    await ensureLessonUnlocked(lesson, completed);
    await markLessonComplete(lesson, completed);
    return Lesson.fromJson(lessonJson(lesson, completed: true));
  }

  /// The lesson's quiz, without revealing which choices are correct.
  Future<Quiz> getQuiz(int lessonId) async {
    final lesson = await getDocOrThrow('lessons', '$lessonId', 'Lesson');
    final quizId = lesson['quiz_id'];
    if (quizId == null) throw const AppException('Quiz not found');
    final quiz = await getDocOrThrow('quizzes', '${asInt(quizId)}', 'Quiz');
    return Quiz.fromJson({
      'id': asInt(quiz['id']),
      'lesson_id': asInt(quiz['lesson_id']),
      'title': quiz['title'] ?? '',
      'passing_score': asInt(quiz['passing_score']),
      'questions': [
        for (final q in sortedQuestions(quiz))
          {
            'id': asInt(q['id']),
            'text': q['text'] ?? '',
            'order_index': asInt(q['order_index']),
            'choices': [
              for (final c in choicesOf(q))
                {'id': asInt(c['id']), 'text': c['text'] ?? ''},
            ],
          },
      ],
    });
  }

  /// The signed-in learner's attempts at [quizId], newest first.
  Future<List<QuizAttempt>> getAttempts(int quizId) async {
    final snap = await db
        .collection('quiz_attempts')
        .where('user_id', isEqualTo: currentUid)
        .where('quiz_id', isEqualTo: quizId)
        .get();
    return [
      for (final d in snap.docs)
        QuizAttempt.fromJson({
          'id': d.id,
          'quiz_id': asInt(d.data()['quiz_id']),
          'score': asInt(d.data()['score']),
          'total': asInt(d.data()['total']),
          'passed': d.data()['passed'] == true,
          'submitted_at': iso(d.data()['submitted_at']),
        }),
    ]..sort((a, b) => b.submittedAt.compareTo(a.submittedAt));
  }
}
