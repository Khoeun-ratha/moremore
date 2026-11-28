import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/progress.dart';
import 'firebase_db.dart';

/// Lessons of a course in unlock order.
Future<List<Map<String, dynamic>>> courseLessons(int courseId) async =>
    sortLessons(await docsWhere('lessons', 'course_id', courseId));

/// Lessons unlock in order: a lesson can be completed (or its quiz taken)
/// only once every lesson before it is complete. Redoing a completed lesson
/// is always allowed.
Future<void> ensureLessonUnlocked(
  Map<String, dynamic> lesson,
  Set<int> completed,
) async {
  final id = asInt(lesson['id']);
  if (completed.contains(id)) return;
  for (final earlier in await courseLessons(asInt(lesson['course_id']))) {
    if (asInt(earlier['id']) == id) return;
    if (!completed.contains(asInt(earlier['id']))) {
      throw const AppException('Complete the previous lessons first');
    }
  }
}

/// Records the lesson as complete (keeping the first completion date) and
/// issues the course certificate once every lesson in the course is done.
Future<void> markLessonComplete(
  Map<String, dynamic> lesson,
  Set<int> completed,
) async {
  final uid = currentUid;
  final lessonId = asInt(lesson['id']);
  final courseId = asInt(lesson['course_id']);
  if (!completed.contains(lessonId)) {
    await db.collection('lesson_progress').doc('${uid}_$lessonId').set({
      'user_id': uid,
      'lesson_id': lessonId,
      'course_id': courseId,
      'completed': true,
      'completed_at': FieldValue.serverTimestamp(),
    });
  }
  final done = {...completed, lessonId};
  await _maybeIssueCertificate(courseId, done);
}

String _certificateNumber() {
  final rng = Random.secure();
  final hex = List.generate(
    6,
    (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  return 'CERT-${hex.toUpperCase()}';
}

Future<void> _maybeIssueCertificate(int courseId, Set<int> completed) async {
  final lessons = await courseLessons(courseId);
  if (lessons.isEmpty) return;
  if (lessons.any((l) => !completed.contains(asInt(l['id'])))) return;
  final uid = currentUid;
  final mine = await db
      .collection('certificates')
      .where('user_id', isEqualTo: uid)
      .where('course_id', isEqualTo: courseId)
      .get();
  if (mine.docs.isNotEmpty) return;
  await db.collection('certificates').doc('${uid}_$courseId').set({
    'user_id': uid,
    'course_id': courseId,
    'certificate_number': _certificateNumber(),
    'issued_at': FieldValue.serverTimestamp(),
  });
}

Map<String, dynamic> _courseProgress(
  Map<String, dynamic> course,
  List<Map<String, dynamic>> lessons,
  Set<int> completed,
) {
  final total = lessons.length;
  final done = lessons.where((l) => completed.contains(asInt(l['id']))).length;
  return {
    'course_id': asInt(course['id']),
    'course_title': course['title'] ?? '',
    'total_lessons': total,
    'completed_lessons': done,
    'percentage': total == 0 ? 0.0 : round2(done / total * 100),
  };
}

class ProgressApi {
  Future<OverallProgress> me() async {
    final results = await Future.wait([
      db.collection('courses').get(),
      db.collection('lessons').get(),
      completedLessonIds(),
    ]);
    final courses = [
      for (final d in (results[0] as QuerySnapshot<Map<String, dynamic>>).docs)
        d.data(),
    ]..sort((a, b) => asInt(a['id']).compareTo(asInt(b['id'])));
    final byCourse = <int, List<Map<String, dynamic>>>{};
    for (final d
        in (results[1] as QuerySnapshot<Map<String, dynamic>>).docs) {
      byCourse.putIfAbsent(asInt(d.data()['course_id']), () => []).add(d.data());
    }
    final completed = results[2] as Set<int>;
    final items = [
      for (final c in courses)
        _courseProgress(c, byCourse[asInt(c['id'])] ?? const [], completed),
    ];
    final total = items.fold<int>(0, (s, i) => s + (i['total_lessons'] as int));
    final done = items.fold<int>(
      0,
      (s, i) => s + (i['completed_lessons'] as int),
    );
    return OverallProgress.fromJson({
      'courses': items,
      'overall_percentage': total == 0 ? 0.0 : round2(done / total * 100),
    });
  }

  Future<CourseProgress> forCourse(int courseId) async {
    final course = await getDocOrThrow('courses', '$courseId', 'Course');
    final results = await Future.wait([
      courseLessons(courseId),
      completedLessonIds(),
    ]);
    return CourseProgress.fromJson(
      _courseProgress(
        course,
        results[0] as List<Map<String, dynamic>>,
        results[1] as Set<int>,
      ),
    );
  }
}
