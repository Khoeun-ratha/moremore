import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/game.dart';
import '../models/page.dart';
import 'firebase_db.dart';

class _Attempt {
  _Attempt(this.id, Map<String, dynamic> d)
    : userId = d['user_id'] as String? ?? '',
      fullName = d['full_name'] as String? ?? '',
      courseId = (d['course_id'] as num?)?.toInt(),
      score = asInt(d['score']),
      total = asInt(d['total']),
      submittedAt = iso(d['submitted_at']);

  final String id;
  final String userId;
  final String fullName;
  final int? courseId;
  final int score;
  final int total;
  final String submittedAt;

  /// Best first: higher percentage, then higher raw score, then earlier.
  int compareTo(_Attempt other) {
    final byPct = (other.score / other.total).compareTo(score / total);
    if (byPct != 0) return byPct;
    final byScore = other.score.compareTo(score);
    if (byScore != 0) return byScore;
    return submittedAt.compareTo(other.submittedAt);
  }
}

class GamesApi {
  Future<List<Map<String, dynamic>>> _questions(int? courseId) async {
    final snap = courseId == null
        ? await db.collection('quizzes').get()
        : await db
              .collection('quizzes')
              .where('course_id', isEqualTo: courseId)
              .get();
    return [for (final d in snap.docs) ...sortedQuestions(d.data())];
  }

  Future<List<GameQuestion>> randomQuiz({int? courseId, int count = 20}) async {
    final all = await _questions(courseId);
    if (all.isEmpty) {
      throw AppException(
        courseId != null
            ? 'No quiz questions available for this course yet'
            : 'No quiz questions available yet',
      );
    }
    all.shuffle(Random());
    return [
      for (final q in all.take(count))
        GameQuestion.fromJson({
          'id': asInt(q['id']),
          'text': q['text'] ?? '',
          'choices': [
            for (final c in choicesOf(q))
              {
                'id': asInt(c['id']),
                'text': c['text'] ?? '',
                'is_correct': c['is_correct'] == true,
              },
          ],
        }),
    ];
  }

  Future<GameResult> submit(Map<int, int> answers, {int? courseId}) async {
    if (answers.isEmpty) throw const AppException('Submit at least one answer');
    final byId = {for (final q in await _questions(null)) asInt(q['id']): q};
    if (answers.keys.any((id) => !byId.containsKey(id))) {
      throw const AppException('One or more questions are invalid');
    }
    final (results, score) = grade([
      for (final id in answers.keys) byId[id]!,
    ], answers);
    final total = results.length;

    final uid = currentUid;
    final me = await getDocOrThrow('users', uid, 'User');
    await db.collection('game_attempts').add({
      'user_id': uid,
      'full_name': me['full_name'],
      'course_id': courseId,
      'score': score,
      'total': total,
      'submitted_at': FieldValue.serverTimestamp(),
    });

    final ranked = await _rankAllPlayers();
    final mine = ranked.indexWhere((a) => a.userId == uid);
    return GameResult.fromJson({
      'score': score,
      'total': total,
      'percentage': round2(score / total * 100),
      'submitted_at': DateTime.now().toUtc().toIso8601String(),
      'answers': results,
      'rank': mine < 0 ? null : mine + 1,
    });
  }

  Future<List<_Attempt>> _allAttempts() async {
    final snap = await db.collection('game_attempts').get();
    return [for (final d in snap.docs) _Attempt(d.id, d.data())];
  }

  /// Every player's single best round, best first.
  Future<List<_Attempt>> _rankAllPlayers() async {
    final best = <String, _Attempt>{};
    for (final a in await _allAttempts()) {
      if (a.total <= 0) continue;
      final current = best[a.userId];
      if (current == null || a.compareTo(current) < 0) best[a.userId] = a;
    }
    return best.values.toList()..sort((a, b) => a.compareTo(b));
  }

  Future<List<GameAttempt>> myAttempts({int limit = 20}) async {
    final snap = await db
        .collection('game_attempts')
        .where('user_id', isEqualTo: currentUid)
        .get();
    final attempts = [for (final d in snap.docs) _Attempt(d.id, d.data())]
      ..sort((a, b) => b.submittedAt.compareTo(a.submittedAt));
    return [
      for (final a in attempts.take(limit))
        GameAttempt.fromJson({
          'id': a.id,
          'course_id': a.courseId,
          'score': a.score,
          'total': a.total,
          'submitted_at': a.submittedAt,
        }),
    ];
  }

  Future<List<LeaderboardEntry>> leaderboard({int limit = 20}) async {
    final ranked = await _rankAllPlayers();
    return [
      for (var i = 0; i < ranked.length && i < limit; i++)
        LeaderboardEntry.fromJson({
          'rank': i + 1,
          'user_id': ranked[i].userId,
          'full_name': ranked[i].fullName,
          'score': ranked[i].score,
          'total': ranked[i].total,
          'percentage': round2(ranked[i].score / ranked[i].total * 100),
          'achieved_at': ranked[i].submittedAt,
        }),
    ];
  }

  /// Admin only (the rules let only admins list users).
  Future<Page<AdminGameAttempt>> adminListAttempts({
    String? q,
    int page = 1,
    int pageSize = 20,
  }) async {
    final results = await Future.wait([
      _allAttempts(),
      db.collection('users').get(),
      db.collection('courses').get(),
    ]);
    final users = {
      for (final d
          in (results[1] as QuerySnapshot<Map<String, dynamic>>).docs)
        d.id: d.data(),
    };
    final courses = {
      for (final d
          in (results[2] as QuerySnapshot<Map<String, dynamic>>).docs)
        asInt(d.data()['id']): d.data()['title'] as String?,
    };
    var rows = (results[0] as List<_Attempt>)
        .where((a) => users.containsKey(a.userId))
        .toList();
    if (q != null && q.isNotEmpty) {
      final needle = q.toLowerCase();
      rows = rows.where((a) {
        final u = users[a.userId]!;
        return '${u['full_name']}'.toLowerCase().contains(needle) ||
            '${u['email']}'.toLowerCase().contains(needle);
      }).toList();
    }
    rows.sort((a, b) => b.submittedAt.compareTo(a.submittedAt));
    return Page(
      items: [
        for (final a in rows.skip((page - 1) * pageSize).take(pageSize))
          AdminGameAttempt.fromJson({
            'id': a.id,
            'user_id': a.userId,
            'user_full_name': users[a.userId]!['full_name'] ?? '',
            'user_email': users[a.userId]!['email'] ?? '',
            'course_id': a.courseId,
            'course_title': a.courseId == null ? null : courses[a.courseId],
            'score': a.score,
            'total': a.total,
            'percentage': a.total == 0 ? 0.0 : round2(a.score / a.total * 100),
            'submitted_at': a.submittedAt,
          }),
      ],
      total: rows.length,
      page: page,
      pageSize: pageSize,
    );
  }

  Future<void> adminDeleteAttempt(String attemptId) async {
    await db.collection('game_attempts').doc(attemptId).delete();
  }
}
