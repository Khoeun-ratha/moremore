import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/games/scoring.dart';

void main() {
  test('a wrong answer or a timeout scores nothing', () {
    expect(
      GameScoring.pointsFor(correct: false, timeLeftFraction: 1, streakBefore: 4),
      0,
    );
  });

  test('an instant correct answer with no streak earns base + full speed bonus', () {
    expect(
      GameScoring.pointsFor(correct: true, timeLeftFraction: 1, streakBefore: 0),
      150,
    );
  });

  test('the speed bonus shrinks with the time left', () {
    expect(
      GameScoring.pointsFor(correct: true, timeLeftFraction: 0.5, streakBefore: 0),
      125,
    );
    expect(
      GameScoring.pointsFor(correct: true, timeLeftFraction: 0, streakBefore: 0),
      100,
    );
  });

  test('the streak bonus adds 10 per earlier correct answer, up to 50', () {
    expect(
      GameScoring.pointsFor(correct: true, timeLeftFraction: 0, streakBefore: 2),
      120,
    );
    expect(
      GameScoring.pointsFor(correct: true, timeLeftFraction: 0, streakBefore: 9),
      150,
    );
  });

  test('one question is never worth more than the maximum', () {
    expect(
      GameScoring.pointsFor(correct: true, timeLeftFraction: 2, streakBefore: 99),
      GameScoring.maxPointsPerQuestion,
    );
  });
}
