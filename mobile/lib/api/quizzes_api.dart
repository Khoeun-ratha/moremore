import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/quiz.dart';
import 'firebase_db.dart';
import 'progress_api.dart';

class QuizzesApi {
  /// Grades on the device (there is no server on the free plan), stores the
  /// attempt, and completes the lesson when the learner passes.
  Future<QuizResult> submit(int quizId, Map<int, int> answers) async {
    final quiz = await getDocOrThrow('quizzes', '$quizId', 'Quiz');
    final questions = sortedQuestions(quiz);
    if (questions.isEmpty) throw const AppException('Quiz has no questions');
    final lesson = await getDocOrThrow(
      'lessons',
      '${asInt(quiz['lesson_id'])}',
      'Lesson',
    );
    final completed = await completedLessonIds();
    await ensureLessonUnlocked(lesson, completed);

    final (results, score) = grade(questions, answers);
    final total = questions.length;
    final percentage = round2(score / total * 100);
    final passed = percentage >= asInt(quiz['passing_score']);

    final ref = await db.collection('quiz_attempts').add({
      'user_id': currentUid,
      'quiz_id': quizId,
      'score': score,
      'total': total,
      'passed': passed,
      'submitted_at': FieldValue.serverTimestamp(),
      'answers': [
        for (final r in results)
          {
            'question_id': r['question_id'],
            'selected_choice_id': r['selected_choice_id'],
            'is_correct': r['is_correct'],
          },
      ],
    });
    if (passed) await markLessonComplete(lesson, completed);

    return QuizResult.fromJson({
      'attempt_id': ref.id,
      'score': score,
      'total': total,
      'percentage': percentage,
      'passed': passed,
      'submitted_at': DateTime.now().toUtc().toIso8601String(),
      'answers': results,
    });
  }

  Future<QuizResult> getAttemptDetail(String attemptId) async {
    final attempt = await getDocOrThrow(
      'quiz_attempts',
      attemptId,
      'Quiz attempt',
    );
    final quiz = await getDocOrThrow(
      'quizzes',
      '${asInt(attempt['quiz_id'])}',
      'Quiz',
    );
    final correctByQuestion = <int, int>{
      for (final q in sortedQuestions(quiz))
        if (correctChoiceId(q) != null) asInt(q['id']): correctChoiceId(q)!,
    };
    // Answers to questions an admin has since replaced are gone; show what
    // remains rather than failing to open the attempt at all.
    final answers = [
      for (final a in (attempt['answers'] as List? ?? const []))
        if (correctByQuestion.containsKey(asInt((a as Map)['question_id'])))
          {
            'question_id': asInt(a['question_id']),
            'selected_choice_id': (a['selected_choice_id'] as num?)?.toInt(),
            'correct_choice_id': correctByQuestion[asInt(a['question_id'])],
            'is_correct': a['is_correct'] == true,
          },
    ];
    final total = asInt(attempt['total']);
    return QuizResult.fromJson({
      'attempt_id': attemptId,
      'score': asInt(attempt['score']),
      'total': total,
      'percentage': total == 0 ? 0.0 : round2(asInt(attempt['score']) / total * 100),
      'passed': attempt['passed'] == true,
      'submitted_at': iso(attempt['submitted_at']),
      'answers': answers,
    });
  }
}
