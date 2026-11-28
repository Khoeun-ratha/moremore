import 'quiz.dart' show AnswerResult;

/// The ways to play. Stored on each attempt as [GameMode.name].
enum GameMode {
  /// Random questions from every course.
  quick,

  /// Random questions from one course.
  course,

  /// The same questions for everyone today; one scored try per day.
  daily;

  static GameMode fromName(String? name) =>
      GameMode.values.where((m) => m.name == name).firstOrNull ?? GameMode.quick;
}

/// What to start when the player taps a mode.
class GameLaunch {
  const GameLaunch({required this.mode, this.courseId, this.courseTitle});

  const GameLaunch.quick() : this(mode: GameMode.quick);
  const GameLaunch.daily() : this(mode: GameMode.daily);

  final GameMode mode;
  final int? courseId;
  final String? courseTitle;
}

/// Unlike a lesson quiz's [Choice], this carries [isCorrect] — the game is
/// casual practice, so the answer is known up front and the app shows
/// right/wrong feedback the instant a choice is tapped, no round trip.
class GameChoice {
  final int id;
  final String text;
  final bool isCorrect;

  GameChoice({required this.id, required this.text, required this.isCorrect});

  factory GameChoice.fromJson(Map<String, dynamic> json) => GameChoice(
    id: json['id'] as int,
    text: json['text'] as String,
    isCorrect: json['is_correct'] as bool,
  );
}

class GameQuestion {
  final int id;
  final String text;
  final List<GameChoice> choices;

  GameQuestion({required this.id, required this.text, required this.choices});

  factory GameQuestion.fromJson(Map<String, dynamic> json) => GameQuestion(
    id: json['id'] as int,
    text: json['text'] as String,
    choices: (json['choices'] as List)
        .map((e) => GameChoice.fromJson(e as Map<String, dynamic>))
        .toList(),
  );
}

class GameResult {
  final int score;
  final int total;
  final double percentage;
  final DateTime submittedAt;
  final List<AnswerResult> answers;

  /// Points for this round (speed and streak bonuses included).
  final int points;

  /// Longest run of correct answers in a row this round.
  final int bestStreak;

  /// True when this round beat the player's previous best points.
  final bool isPersonalBest;

  /// The player's place on the board this round counts for (today's board
  /// for the Daily Challenge, the all-time board otherwise). Null if it
  /// couldn't be worked out.
  final int? rank;

  GameResult({
    required this.score,
    required this.total,
    required this.percentage,
    required this.submittedAt,
    required this.answers,
    required this.points,
    required this.bestStreak,
    required this.isPersonalBest,
    required this.rank,
  });

  factory GameResult.fromJson(Map<String, dynamic> json) => GameResult(
    score: json['score'] as int,
    total: json['total'] as int,
    percentage: (json['percentage'] as num).toDouble(),
    submittedAt: DateTime.parse(json['submitted_at'] as String),
    answers: (json['answers'] as List)
        .map((e) => AnswerResult.fromJson(e as Map<String, dynamic>))
        .toList(),
    points: json['points'] as int? ?? 0,
    bestStreak: json['best_streak'] as int? ?? 0,
    isPersonalBest: json['is_personal_best'] as bool? ?? false,
    rank: json['rank'] as int?,
  );
}

class GameAttempt {
  final String id;
  final int? courseId;
  final int score;
  final int total;
  final int points;
  final int bestStreak;
  final GameMode mode;

  /// Local calendar day (yyyy-MM-dd) the round was played.
  final String? day;
  final DateTime submittedAt;

  GameAttempt({
    required this.id,
    required this.courseId,
    required this.score,
    required this.total,
    required this.points,
    required this.bestStreak,
    required this.mode,
    required this.day,
    required this.submittedAt,
  });

  factory GameAttempt.fromJson(Map<String, dynamic> json) => GameAttempt(
    id: json['id'] as String,
    courseId: json['course_id'] as int?,
    score: json['score'] as int,
    total: json['total'] as int,
    points: json['points'] as int? ?? 0,
    bestStreak: json['best_streak'] as int? ?? 0,
    mode: GameMode.fromName(json['mode'] as String?),
    day: json['day'] as String?,
    submittedAt: DateTime.parse(json['submitted_at'] as String),
  );
}

/// A game attempt with the submitting user's identity attached — only
/// ever returned from admin-only endpoints.
class AdminGameAttempt {
  final String id;
  final String userId;
  final String userFullName;
  final String userEmail;
  final int? courseId;
  final String? courseTitle;
  final int score;
  final int total;
  final double percentage;
  final DateTime submittedAt;

  AdminGameAttempt({
    required this.id,
    required this.userId,
    required this.userFullName,
    required this.userEmail,
    required this.courseId,
    required this.courseTitle,
    required this.score,
    required this.total,
    required this.percentage,
    required this.submittedAt,
  });

  factory AdminGameAttempt.fromJson(Map<String, dynamic> json) =>
      AdminGameAttempt(
        id: json['id'] as String,
        userId: json['user_id'] as String,
        userFullName: json['user_full_name'] as String,
        userEmail: json['user_email'] as String,
        courseId: json['course_id'] as int?,
        courseTitle: json['course_title'] as String?,
        score: json['score'] as int,
        total: json['total'] as int,
        percentage: (json['percentage'] as num).toDouble(),
        submittedAt: DateTime.parse(json['submitted_at'] as String),
      );
}

/// A player's single best round on a board, ranked by points.
class LeaderboardEntry {
  final int rank;
  final String userId;
  final String fullName;
  final int points;
  final int score;
  final int total;
  final double percentage;
  final DateTime achievedAt;

  LeaderboardEntry({
    required this.rank,
    required this.userId,
    required this.fullName,
    required this.points,
    required this.score,
    required this.total,
    required this.percentage,
    required this.achievedAt,
  });

  factory LeaderboardEntry.fromJson(Map<String, dynamic> json) =>
      LeaderboardEntry(
        rank: json['rank'] as int,
        userId: json['user_id'] as String,
        fullName: json['full_name'] as String,
        points: json['points'] as int? ?? 0,
        score: json['score'] as int,
        total: json['total'] as int,
        percentage: (json['percentage'] as num).toDouble(),
        achievedAt: DateTime.parse(json['achieved_at'] as String),
      );
}
