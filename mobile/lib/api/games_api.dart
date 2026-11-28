import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../games/scoring.dart';
import '../models/game.dart';
import '../models/page.dart';
import 'firebase_db.dart';

/// Local calendar day as yyyy-MM-dd: the Daily Challenge changes at local
/// midnight and "today's" leaderboard covers this day.
String gameDayKey([DateTime? when]) {
  final d = (when ?? DateTime.now()).toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

class _Attempt {
  _Attempt(this.id, Map<String, dynamic> d)
    : userId = d['user_id'] as String? ?? '',
      fullName = d['full_name'] as String? ?? '',
      courseId = (d['course_id'] as num?)?.toInt(),
      score = asInt(d['score']),
      total = asInt(d['total']),
      // Rounds played before points existed count 100 per correct answer.
      points = d['points'] == null ? asInt(d['score']) * 100 : asInt(d['points']),
      bestStreak = asInt(d['best_streak']),
      mode = GameMode.fromName(d['mode'] as String?),
      day = d['day'] as String?,
      submittedAt = iso(d['submitted_at']);

  final String id;
  final String userId;
  final String fullName;
  final int? courseId;
  final int score;
  final int total;
  final int points;
  final int bestStreak;
  final GameMode mode;
  final String? day;
  final String submittedAt;

  double get percentage => total == 0 ? 0 : round2(score / total * 100);

  /// Best first: more points, then more correct answers, then earlier.
  int compareTo(_Attempt other) {
    final byPoints = other.points.compareTo(points);
    if (byPoints != 0) return byPoints;
    final byScore = other.score.compareTo(score);
    if (byScore != 0) return byScore;
    return submittedAt.compareTo(other.submittedAt);
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'course_id': courseId,
    'score': score,
    'total': total,
    'points': points,
    'best_streak': bestStreak,
    'mode': mode.name,
    'day': day,
    'submitted_at': submittedAt,
  };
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

  GameQuestion _toGameQuestion(Map<String, dynamic> q) =>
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
      });

  /// A random round from every course, or from one course.
  Future<List<GameQuestion>> randomQuiz({
    int? courseId,
    int count = GameScoring.questionsPerRound,
  }) async {
    final all = await _questions(courseId);
    if (all.isEmpty) {
      throw AppException(
        courseId != null
            ? 'No quiz questions available for this course yet'
            : 'No quiz questions available yet',
        key: courseId != null ? 'noQuestionsForCourse' : 'noQuestionsYet',
      );
    }
    all.shuffle(Random());
    return [for (final q in all.take(count)) _toGameQuestion(q)];
  }

  /// Today's Daily Challenge: the same questions, in the same order, for
  /// everyone, chosen by shuffling every question with today's date as the
  /// seed.
  Future<List<GameQuestion>> dailyQuiz({
    int count = GameScoring.questionsPerRound,
  }) async {
    final all = await _questions(null)
      ..sort((a, b) => asInt(a['id']).compareTo(asInt(b['id'])));
    if (all.isEmpty) {
      throw const AppException(
        'No quiz questions available yet',
        key: 'noQuestionsYet',
      );
    }
    final seed = int.parse(gameDayKey().replaceAll('-', ''));
    all.shuffle(Random(seed));
    return [for (final q in all.take(count)) _toGameQuestion(q)];
  }

  /// Saves a finished round and works out its rank and personal best.
  ///
  /// [questionIds] are every question shown, in order; [answers] maps a
  /// question to the chosen choice, and has no entry when time ran out.
  /// [points] and [bestStreak] come from the play screen, which times each
  /// answer (see [GameScoring]).
  Future<GameResult> submit({
    required GameLaunch launch,
    required List<int> questionIds,
    required Map<int, int> answers,
    required int points,
    required int bestStreak,
  }) async {
    if (questionIds.isEmpty) {
      throw const AppException('Submit at least one answer');
    }
    final byId = {for (final q in await _questions(null)) asInt(q['id']): q};
    if (questionIds.any((id) => !byId.containsKey(id))) {
      throw const AppException('One or more questions are invalid');
    }
    final (results, score) = grade([
      for (final id in questionIds) byId[id]!,
    ], answers);
    final total = results.length;
    // Never store more than the round could possibly be worth.
    final cappedPoints = points.clamp(
      0,
      total * GameScoring.maxPointsPerQuestion,
    );

    final uid = currentUid;
    final today = gameDayKey();
    final mine = await _myAttempts(uid);
    if (launch.mode == GameMode.daily &&
        mine.any((a) => a.mode == GameMode.daily && a.day == today)) {
      throw const AppException(
        "You've already played today's challenge",
        key: 'dailyAlreadyPlayed',
      );
    }
    final previousBest = mine.fold<int>(0, (best, a) => max(best, a.points));

    final me = await getDocOrThrow('users', uid, 'User');
    await db.collection('game_attempts').add({
      'user_id': uid,
      'full_name': me['full_name'],
      'course_id': launch.courseId,
      'mode': launch.mode.name,
      'day': today,
      'score': score,
      'total': total,
      'points': cappedPoints,
      'best_streak': bestStreak,
      'submitted_at': FieldValue.serverTimestamp(),
    });

    final board = await _rankPlayers(
      daily: launch.mode == GameMode.daily,
    );
    final place = board.indexWhere((a) => a.userId == uid);
    return GameResult.fromJson({
      'score': score,
      'total': total,
      'percentage': round2(score / total * 100),
      'submitted_at': DateTime.now().toUtc().toIso8601String(),
      'answers': results,
      'points': cappedPoints,
      'best_streak': bestStreak,
      'is_personal_best': mine.isNotEmpty && cappedPoints > previousBest,
      'rank': place < 0 ? null : place + 1,
    });
  }

  Future<List<_Attempt>> _allAttempts() async {
    final snap = await db.collection('game_attempts').get();
    return [for (final d in snap.docs) _Attempt(d.id, d.data())];
  }

  Future<List<_Attempt>> _myAttempts(String uid) async {
    final snap = await db
        .collection('game_attempts')
        .where('user_id', isEqualTo: uid)
        .get();
    return [for (final d in snap.docs) _Attempt(d.id, d.data())]
      ..sort((a, b) => b.submittedAt.compareTo(a.submittedAt));
  }

  /// Every player's single best round, best first. [daily] limits it to
  /// today's Daily Challenge.
  Future<List<_Attempt>> _rankPlayers({bool daily = false}) async {
    final today = gameDayKey();
    final best = <String, _Attempt>{};
    for (final a in await _allAttempts()) {
      if (a.total <= 0) continue;
      if (daily && !(a.mode == GameMode.daily && a.day == today)) continue;
      final current = best[a.userId];
      if (current == null || a.compareTo(current) < 0) best[a.userId] = a;
    }
    return best.values.toList()..sort((a, b) => a.compareTo(b));
  }

  /// The signed-in player's rounds, newest first.
  Future<List<GameAttempt>> myAttempts({int? limit}) async {
    final attempts = await _myAttempts(currentUid);
    return [
      for (final a in limit == null ? attempts : attempts.take(limit))
        GameAttempt.fromJson(a.toJson()),
    ];
  }

  Future<List<LeaderboardEntry>> leaderboard({
    int limit = 20,
    bool daily = false,
  }) async {
    final ranked = await _rankPlayers(daily: daily);
    return [
      for (var i = 0; i < ranked.length && i < limit; i++)
        LeaderboardEntry.fromJson({
          'rank': i + 1,
          'user_id': ranked[i].userId,
          'full_name': ranked[i].fullName,
          'points': ranked[i].points,
          'score': ranked[i].score,
          'total': ranked[i].total,
          'percentage': ranked[i].percentage,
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
            'percentage': a.percentage,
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

/// Days in a row (ending today, or yesterday if not played yet today) with
/// at least one round played.
int dayStreak(List<GameAttempt> attempts, [DateTime? now]) {
  final days = {
    for (final a in attempts) a.day ?? gameDayKey(a.submittedAt),
  };
  var cursor = (now ?? DateTime.now()).toLocal();
  if (!days.contains(gameDayKey(cursor))) {
    cursor = cursor.subtract(const Duration(days: 1));
  }
  var streak = 0;
  while (days.contains(gameDayKey(cursor))) {
    streak++;
    cursor = cursor.subtract(const Duration(days: 1));
  }
  return streak;
}
