/// Points for the Rean+ games. Pure functions, so they are easy to test.
///
/// Per question:
///   * wrong answer or time ran out: 0 points, and the streak resets;
///   * correct answer: 100 base
///       + up to 50 for speed (in proportion to the time left)
///       + 10 for every correct answer in a row before this one, up to +50.
/// So one question is worth at most [maxPointsPerQuestion].
class GameScoring {
  GameScoring._();

  /// Seconds the player has for each question.
  static const secondsPerQuestion = 15;

  /// Questions in one round.
  static const questionsPerRound = 10;

  static const basePoints = 100;
  static const maxSpeedBonus = 50;
  static const streakStep = 10;
  static const maxStreakBonus = 50;
  static const maxPointsPerQuestion = basePoints + maxSpeedBonus + maxStreakBonus;

  /// Points earned for one question.
  ///
  /// [timeLeftFraction] is 1.0 right when the question appears and 0.0 when
  /// time runs out. [streakBefore] is how many correct answers in a row came
  /// just before this one.
  static int pointsFor({
    required bool correct,
    required double timeLeftFraction,
    required int streakBefore,
  }) {
    if (!correct) return 0;
    final speed = (maxSpeedBonus * timeLeftFraction.clamp(0.0, 1.0)).round();
    final streak = (streakBefore * streakStep).clamp(0, maxStreakBonus);
    return basePoints + speed + streak;
  }
}
