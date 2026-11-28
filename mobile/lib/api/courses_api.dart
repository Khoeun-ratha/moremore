import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/course.dart';
import '../models/page.dart';
import '../models/review.dart';
import 'firebase_db.dart';

class CoursesApi {
  Future<List<Map<String, dynamic>>> _allCourses() async {
    final snap = await db.collection('courses').get();
    return [for (final d in snap.docs) d.data()];
  }

  Future<Page<Course>> list({
    String? q,
    String? category,
    int page = 1,
    int pageSize = 20,
  }) async {
    final results = await Future.wait([_allCourses(), ratingMap()]);
    var courses = results[0] as List<Map<String, dynamic>>;
    final ratings = results[1] as Map<int, (double, int)>;
    if (category != null && category.isNotEmpty) {
      courses = courses.where((c) => c['category'] == category).toList();
    }
    if (q != null && q.isNotEmpty) {
      final needle = q.toLowerCase();
      courses = courses
          .where(
            (c) =>
                '${c['title']}'.toLowerCase().contains(needle) ||
                '${c['description']}'.toLowerCase().contains(needle),
          )
          .toList();
    }
    courses.sort((a, b) {
      final byDate = iso(b['created_at']).compareTo(iso(a['created_at']));
      return byDate != 0 ? byDate : asInt(b['id']).compareTo(asInt(a['id']));
    });
    final start = (page - 1) * pageSize;
    final items = courses.skip(start).take(pageSize);
    return Page(
      items: [for (final c in items) Course.fromJson(courseJson(c, ratings))],
      total: courses.length,
      page: page,
      pageSize: pageSize,
    );
  }

  Future<CourseDetail> get(int id) async {
    final course = await getDocOrThrow('courses', '$id', 'Course');
    final lessons = await db
        .collection('lessons')
        .where('course_id', isEqualTo: id)
        .count()
        .get();
    final ratings = await ratingMap();
    return CourseDetail.fromJson({
      ...courseJson(course, ratings),
      'lesson_count': lessons.count ?? 0,
    });
  }

  /// Same heuristic the backend used: skip courses already started, prefer
  /// categories the learner engaged with, then best-rated, then newest.
  Future<List<Course>> recommended({int limit = 5}) async {
    final results = await Future.wait([
      _allCourses(),
      ratingMap(),
      docsWhere('lesson_progress', 'user_id', currentUid),
    ]);
    final courses = results[0] as List<Map<String, dynamic>>;
    final ratings = results[1] as Map<int, (double, int)>;
    final progress = results[2] as List<Map<String, dynamic>>;
    final byId = {for (final c in courses) asInt(c['id']): c};
    final started = {
      for (final p in progress)
        if (byId.containsKey(asInt(p['course_id']))) asInt(p['course_id']),
    };
    final categories = {for (final id in started) byId[id]!['category']};

    int compare(Map<String, dynamic> a, Map<String, dynamic> b) {
      int flag(Map<String, dynamic> c) =>
          categories.contains(c['category']) ? 1 : 0;
      final ra = ratings[asInt(a['id'])] ?? (0.0, 0);
      final rb = ratings[asInt(b['id'])] ?? (0.0, 0);
      for (final cmp in [
        flag(b).compareTo(flag(a)),
        rb.$1.compareTo(ra.$1),
        rb.$2.compareTo(ra.$2),
        iso(b['created_at']).compareTo(iso(a['created_at'])),
        asInt(b['id']).compareTo(asInt(a['id'])),
      ]) {
        if (cmp != 0) return cmp;
      }
      return 0;
    }

    final candidates =
        courses.where((c) => !started.contains(asInt(c['id']))).toList()
          ..sort(compare);
    return [
      for (final c in candidates.take(limit))
        Course.fromJson(courseJson(c, ratings)),
    ];
  }

  Map<String, dynamic> _reviewJson(String id, Map<String, dynamic> r) => {
    'id': id,
    'course_id': asInt(r['course_id']),
    'user_id': r['user_id'],
    'reviewer_name': r['reviewer_name'] ?? '',
    'rating': asInt(r['rating']),
    'comment': r['comment'] ?? '',
    'created_at': iso(r['created_at']),
  };

  Future<List<Review>> getReviews(int courseId) async {
    final snap = await db
        .collection('reviews')
        .where('course_id', isEqualTo: courseId)
        .get();
    final reviews = [
      for (final d in snap.docs) Review.fromJson(_reviewJson(d.id, d.data())),
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return reviews;
  }

  /// One review per learner per course (deterministic key); resubmitting
  /// edits it and keeps the original date.
  Future<Review> submitReview(
    int courseId, {
    required int rating,
    String comment = '',
  }) async {
    final uid = currentUid;
    final me = await getDocOrThrow('users', uid, 'User');
    final ref = db.collection('reviews').doc('${courseId}_$uid');
    final existing = (await ref.get()).data();
    final data = {
      'course_id': courseId,
      'user_id': uid,
      'reviewer_name': me['full_name'],
      'rating': rating,
      'comment': comment,
      'created_at': existing?['created_at'] ?? FieldValue.serverTimestamp(),
      'updated_at': FieldValue.serverTimestamp(),
    };
    await ref.set(data);
    return Review.fromJson(
      _reviewJson(ref.id, {
        ...data,
        'created_at': existing?['created_at'] ?? DateTime.now(),
      }),
    );
  }
}
