import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

/// There is no backend server: the app reads and writes Firestore directly
/// and firebase/firestore.rules decide what each account may do. The helpers
/// here turn Firestore documents back into the JSON shapes the models were
/// written for (what the old REST API returned), so screens stay unchanged.

/// This project's Firestore database is named "default", not "(default)".
FirebaseFirestore get db =>
    FirebaseFirestore.instanceFor(app: Firebase.app(), databaseId: 'default');

FirebaseAuth get firebaseAuth => FirebaseAuth.instance;

/// An error with a user-facing message. [key] is a translation key, used in
/// preference to [message] when set (see api_error.dart).
class AppException implements Exception {
  const AppException(this.message, {this.key});

  final String message;
  final String? key;

  @override
  String toString() => message;
}

String get currentUid {
  final user = firebaseAuth.currentUser;
  if (user == null) throw const AppException('Not signed in');
  return user.uid;
}

/// Firestore Timestamp / DateTime / ISO string -> ISO-8601 string.
String iso(Object? value) {
  if (value is Timestamp) return value.toDate().toUtc().toIso8601String();
  if (value is DateTime) return value.toUtc().toIso8601String();
  if (value is String) return value;
  // A serverTimestamp() not yet resolved locally reads back as null: "now".
  return DateTime.now().toUtc().toIso8601String();
}

int asInt(Object? value) => (value as num?)?.toInt() ?? 0;

double round2(num n) => (n * 100).round() / 100;

/// Lessons unlock in this order: order_index, then id.
List<Map<String, dynamic>> sortLessons(Iterable<Map<String, dynamic>> lessons) =>
    lessons.toList()..sort((a, b) {
      final byOrder = asInt(a['order_index']).compareTo(asInt(b['order_index']));
      return byOrder != 0 ? byOrder : asInt(a['id']).compareTo(asInt(b['id']));
    });

Future<List<Map<String, dynamic>>> docsWhere(
  String collection,
  String field,
  Object value,
) async {
  final snap = await db
      .collection(collection)
      .where(field, isEqualTo: value)
      .get();
  return [for (final d in snap.docs) d.data()];
}

Future<Map<String, dynamic>> getDocOrThrow(
  String collection,
  String id,
  String what,
) async {
  final snap = await db.collection(collection).doc(id).get();
  final data = snap.data();
  if (data == null) throw AppException('$what not found');
  return data;
}

/// Lesson ids the signed-in learner has completed.
Future<Set<int>> completedLessonIds() async {
  final rows = await docsWhere('lesson_progress', 'user_id', currentUid);
  return {
    for (final p in rows)
      if (p['completed'] == true) asInt(p['lesson_id']),
  };
}

/// course_id -> (average rating, review count).
Future<Map<int, (double, int)>> ratingMap() async {
  final snap = await db.collection('reviews').get();
  final byCourse = <int, List<int>>{};
  for (final d in snap.docs) {
    final r = d.data();
    byCourse.putIfAbsent(asInt(r['course_id']), () => []).add(asInt(r['rating']));
  }
  return {
    for (final e in byCourse.entries)
      e.key: (
        round2(e.value.reduce((a, b) => a + b) / e.value.length),
        e.value.length,
      ),
  };
}

/// A stored course document -> the JSON the [Course] model reads.
Map<String, dynamic> courseJson(
  Map<String, dynamic> c,
  Map<int, (double, int)> ratings,
) {
  final rating = ratings[asInt(c['id'])];
  return {
    'id': asInt(c['id']),
    'title': c['title'] ?? '',
    'description': c['description'] ?? '',
    'category': c['category'] ?? '',
    'level': c['level'] ?? '',
    'cover_image_url': c['cover_image_url'],
    'created_by': (c['created_by'] ?? '').toString(),
    'created_at': iso(c['created_at']),
    'updated_at': iso(c['updated_at'] ?? c['created_at']),
    'average_rating': rating?.$1,
    'review_count': rating?.$2 ?? 0,
  };
}

/// A stored lesson document -> the JSON the [Lesson] model reads.
Map<String, dynamic> lessonJson(Map<String, dynamic> l, {bool completed = false}) => {
  'id': asInt(l['id']),
  'course_id': asInt(l['course_id']),
  'title': l['title'] ?? '',
  'order_index': asInt(l['order_index']),
  'content': l['content'] ?? '',
  'video_url': l['video_url'],
  'file_url': l['file_url'],
  'created_at': iso(l['created_at']),
  'has_quiz': l['quiz_id'] != null,
  'completed': completed,
};

/// Questions of a stored quiz, in display order.
List<Map<String, dynamic>> sortedQuestions(Map<String, dynamic> quiz) {
  final questions = [
    for (final q in (quiz['questions'] as List? ?? const []))
      Map<String, dynamic>.from(q as Map),
  ];
  questions.sort((a, b) {
    final byOrder = asInt(a['order_index']).compareTo(asInt(b['order_index']));
    return byOrder != 0 ? byOrder : asInt(a['id']).compareTo(asInt(b['id']));
  });
  return questions;
}

List<Map<String, dynamic>> choicesOf(Map<String, dynamic> question) => [
  for (final c in (question['choices'] as List? ?? const []))
    Map<String, dynamic>.from(c as Map),
];

int? correctChoiceId(Map<String, dynamic> question) {
  for (final c in choicesOf(question)) {
    if (c['is_correct'] == true) return asInt(c['id']);
  }
  return null;
}

/// Grades [answers] (question id -> choice id) against [questions], the same
/// way the backend did. Returns the per-question results and the score.
(List<Map<String, dynamic>>, int) grade(
  List<Map<String, dynamic>> questions,
  Map<int, int> answers,
) {
  final results = <Map<String, dynamic>>[];
  var score = 0;
  for (final q in questions) {
    final correct = correctChoiceId(q);
    if (correct == null) {
      throw AppException('Question ${q['id']} has no correct choice configured');
    }
    final selected = answers[asInt(q['id'])];
    final isCorrect = selected == correct;
    if (isCorrect) score++;
    results.add({
      'question_id': asInt(q['id']),
      'selected_choice_id': selected,
      'correct_choice_id': correct,
      'is_correct': isCorrect,
    });
  }
  return (results, score);
}
