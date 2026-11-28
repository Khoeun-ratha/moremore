import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../api/api_error.dart';
import '../../api/api_services.dart';
import '../../games/scoring.dart';
import '../../l10n/l10n_extension.dart';
import '../../models/game.dart';
import '../../state/learning_events.dart';
import '../../theme/app_theme.dart';
import '../../widgets/error_view.dart';
import '../../widgets/quiz_choice_tile.dart';
import 'game_result_screen.dart';

String formatPoints(int points) => NumberFormat.decimalPattern().format(points);

/// A timed round: each question has [GameScoring.secondsPerQuestion] seconds.
/// Answering fast and keeping a streak earns bonus points (see
/// [GameScoring]); the right answer is shown straight away and the round
/// moves on by itself.
class GameScreen extends StatefulWidget {
  const GameScreen({super.key, required this.launch});

  final GameLaunch launch;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen>
    with SingleTickerProviderStateMixin {
  List<GameQuestion>? _questions;
  final Map<int, int> _answers = {}; // question_id -> choice_id
  int _index = 0;
  bool _revealed = false; // the current question is answered or timed out
  int _points = 0;
  int _streak = 0;
  int _bestStreak = 0;
  int? _lastGain; // points from the current question once revealed

  bool _loading = true;
  bool _submitting = false;
  String? _error;
  Timer? _advance;

  /// Runs 0 -> 1 over one question's time limit.
  late final AnimationController _clock =
      AnimationController(
        vsync: this,
        duration: const Duration(seconds: GameScoring.secondsPerQuestion),
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed && !_revealed) _timeUp();
      });

  static const _advanceDelay = Duration(milliseconds: 1700);

  bool get _started => _index > 0 || _revealed;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _advance?.cancel();
    _clock.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    _advance?.cancel();
    _clock.stop();
    setState(() {
      _loading = true;
      _error = null;
      _answers.clear();
      _index = 0;
      _points = 0;
      _streak = 0;
      _bestStreak = 0;
      _revealed = false;
      _lastGain = null;
    });
    try {
      final api = context.read<ApiServices>().games;
      final questions = widget.launch.mode == GameMode.daily
          ? await api.dailyQuiz()
          : await api.randomQuiz(courseId: widget.launch.courseId);
      if (!mounted) return;
      setState(() => _questions = questions);
      if (questions.isNotEmpty) _clock.forward(from: 0);
    } catch (e) {
      if (mounted) setState(() => _error = extractErrorMessage(context, e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  GameQuestion get _question => _questions![_index];

  void _choose(GameChoice choice) {
    if (_revealed) return;
    final timeLeft = 1 - _clock.value;
    _clock.stop();
    final gain = GameScoring.pointsFor(
      correct: choice.isCorrect,
      timeLeftFraction: timeLeft,
      streakBefore: _streak,
    );
    choice.isCorrect
        ? HapticFeedback.lightImpact()
        : HapticFeedback.heavyImpact();
    setState(() {
      _answers[_question.id] = choice.id;
      _revealed = true;
      _lastGain = gain;
      _points += gain;
      _streak = choice.isCorrect ? _streak + 1 : 0;
      _bestStreak = max(_bestStreak, _streak);
    });
    _scheduleNext();
  }

  void _timeUp() {
    HapticFeedback.heavyImpact();
    setState(() {
      _revealed = true;
      _lastGain = 0;
      _streak = 0;
    });
    _scheduleNext();
  }

  void _scheduleNext() {
    _advance?.cancel();
    _advance = Timer(_advanceDelay, _next);
  }

  void _next() {
    _advance?.cancel();
    if (!mounted || !_revealed || _submitting) return;
    if (_index == _questions!.length - 1) {
      _submit();
      return;
    }
    setState(() {
      _index += 1;
      _revealed = false;
      _lastGain = null;
    });
    _clock.forward(from: 0);
  }

  Future<void> _submit() async {
    setState(() => _submitting = true);
    try {
      final questions = _questions!;
      final result = await context.read<ApiServices>().games.submit(
        launch: widget.launch,
        questionIds: [for (final q in questions) q.id],
        answers: Map.of(_answers),
        points: _points,
        bestStreak: _bestStreak,
      );
      if (mounted) {
        // Refreshes Game home's stats and leaderboard underneath.
        context.read<LearningEvents>().progressChanged();
        context.pushReplacement(
          '/game-result',
          extra: GameResultArgs(
            result: result,
            launch: widget.launch,
            questions: questions,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _submitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(extractErrorMessage(context, e))),
        );
      }
    }
  }

  /// Leaving mid-round throws the round away, so ask first (and pause).
  Future<void> _confirmLeave() async {
    if (_submitting) return;
    if (!_started) {
      context.pop();
      return;
    }
    final wasRunning = _clock.isAnimating;
    _clock.stop();
    _advance?.cancel();
    final tr = context.trRead;
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('leaveGameTitle')),
        content: Text(tr('leaveQuizMessage')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('stay')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(tr('leave')),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (leave == true) {
      context.pop();
    } else if (wasRunning) {
      _clock.forward();
    } else if (_revealed) {
      _scheduleNext();
    }
  }

  String _title() => switch (widget.launch.mode) {
    GameMode.daily => context.tr('dailyChallenge'),
    GameMode.course =>
      widget.launch.courseTitle ?? context.tr('courseChallenge'),
    GameMode.quick => context.tr('quickChallenge'),
  };

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    return PopScope(
      canPop: !_started,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_title()),
          leading: IconButton(
            icon: const Icon(Icons.close),
            tooltip: tr('leave'),
            onPressed: _confirmLeave,
          ),
        ),
        body: AnimatedSwitcher(
          duration: AppMotion.fast,
          switchInCurve: AppMotion.curve,
          switchOutCurve: AppMotion.curve,
          child: _buildBody(),
        ),
      ),
    );
  }

  Widget _buildBody() {
    final tr = context.tr;
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return ErrorView(message: _error!, onRetry: _load);
    final questions = _questions!;
    if (questions.isEmpty) return Center(child: Text(tr('noQuestionsYet')));

    final question = _question;
    final total = questions.length;
    final selected = _answers[question.id];
    final isLast = _index == total - 1;

    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      tr('questionOfTotal', {'n': _index + 1, 'total': total}),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const Spacer(),
                    if (_streak >= 2) ...[
                      _StreakChip(streak: _streak),
                      const SizedBox(width: 8),
                    ],
                    _PointsChip(points: _points),
                  ],
                ),
                const SizedBox(height: 10),
                _TimerBar(clock: _clock, frozen: _revealed),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              key: ValueKey(question.id),
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
              children: [
                Text(
                  question.text,
                  style: TextStyle(
                    fontSize: 20,
                    height: 1.35,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 20),
                ...question.choices.map((choice) {
                  final feedback = !_revealed
                      ? ChoiceFeedback.none
                      : choice.isCorrect
                      ? ChoiceFeedback.correct
                      : (choice.id == selected
                            ? ChoiceFeedback.incorrect
                            : ChoiceFeedback.none);
                  return QuizChoiceTile(
                    text: choice.text,
                    selected: selected == choice.id,
                    feedback: feedback,
                    onTap: _revealed ? () {} : () => _choose(choice),
                  );
                }),
                if (_revealed) ...[
                  const SizedBox(height: 10),
                  _RevealLine(
                    correct: (_lastGain ?? 0) > 0,
                    timedOut: selected == null,
                    gain: _lastGain ?? 0,
                  ),
                ],
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: !_revealed || _submitting ? null : _next,
                child: _submitting
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(isLast ? tr('seeResults') : tr('nextQuestion')),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Time left for the current question, as a bar that drains and turns from
/// blue to amber to red, with the seconds remaining.
class _TimerBar extends StatelessWidget {
  const _TimerBar({required this.clock, required this.frozen});

  final AnimationController clock;
  final bool frozen;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: clock,
      builder: (context, _) {
        final left = 1 - clock.value;
        final color = left > 0.5
            ? AppColors.primary
            : left > 0.25
            ? AppColors.warning
            : AppColors.danger;
        final seconds = (left * GameScoring.secondsPerQuestion).ceil();
        return Row(
          children: [
            Icon(Icons.timer_outlined, size: 18, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: left,
                  minHeight: 8,
                  color: color,
                  backgroundColor: AppColors.surfaceHigh,
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 32,
              child: Text(
                '${seconds}s',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: frozen ? AppColors.textMuted : color,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _PointsChip extends StatelessWidget {
  const _PointsChip({required this.points});

  final int points;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.gold.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.star_rounded, size: 16, color: AppColors.gold),
          const SizedBox(width: 4),
          TweenAnimationBuilder<int>(
            tween: IntTween(end: points),
            duration: const Duration(milliseconds: 450),
            builder: (context, value, _) => Text(
              formatPoints(value),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: AppColors.gold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StreakChip extends StatelessWidget {
  const _StreakChip({required this.streak});

  final int streak;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.danger.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.local_fire_department_rounded,
            size: 16,
            color: AppColors.danger,
          ),
          const SizedBox(width: 3),
          Text(
            context.tr('streakCount', {'n': streak}),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: AppColors.danger,
            ),
          ),
        ],
      ),
    );
  }
}

/// "+140 Correct!" / "Not quite" / "Time's up!" under the choices.
class _RevealLine extends StatelessWidget {
  const _RevealLine({
    required this.correct,
    required this.timedOut,
    required this.gain,
  });

  final bool correct;
  final bool timedOut;
  final int gain;

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    final color = correct ? AppColors.success : AppColors.danger;
    final text = correct
        ? tr('correctFeedback')
        : timedOut
        ? tr('timeUp')
        : tr('incorrectFeedback');
    return Row(
      children: [
        Icon(
          correct
              ? Icons.check_circle
              : timedOut
              ? Icons.timer_off_outlined
              : Icons.info_outline,
          size: 18,
          color: color,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ),
        if (correct)
          Text(
            '+${formatPoints(gain)}',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.gold,
            ),
          ),
      ],
    );
  }
}
