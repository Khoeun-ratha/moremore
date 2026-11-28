import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/l10n_extension.dart';
import '../../models/game.dart';
import '../../models/quiz.dart' show AnswerResult;
import '../../theme/app_theme.dart';
import '../../widgets/score_gauge.dart';
import '../../widgets/stat_tile.dart';
import 'game_screen.dart' show formatPoints;

/// A finished round, how it was started (so "Play again" can start the same
/// kind of round) and its questions (for reviewing the missed ones).
class GameResultArgs {
  GameResultArgs({
    required this.result,
    required this.launch,
    required this.questions,
  });

  final GameResult result;
  final GameLaunch launch;
  final List<GameQuestion> questions;
}

class GameResultScreen extends StatelessWidget {
  const GameResultScreen({super.key, required this.args});

  final GameResultArgs args;

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    final result = args.result;
    final didWell = result.percentage >= 70;
    final isDaily = args.launch.mode == GameMode.daily;
    final missed = result.answers.where((a) => !a.isCorrect).toList();
    final questionsById = {for (final q in args.questions) q.id: q};

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('gameResultsTitle')),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: tr('backToHome'),
            // Back to Game home (the round itself was replaced by this page).
            onPressed: () =>
                context.canPop() ? context.pop() : context.go('/games'),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            Center(
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: (didWell ? AppColors.success : AppColors.warning)
                      .withValues(alpha: 0.06),
                ),
                child: ScoreGauge(
                  percentage: result.percentage,
                  label: tr('accuracyLabel'),
                  colors: didWell
                      ? [AppColors.success, AppColors.primary]
                      : [AppColors.warning, AppColors.primaryHigh],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Icon(Icons.star_rounded, color: AppColors.gold, size: 30),
                const SizedBox(width: 6),
                Text(
                  formatPoints(result.points),
                  style: TextStyle(
                    fontSize: 36,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  tr('pointsUnit'),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              didWell ? tr('greatJob') : tr('keepPracticing'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: AppColors.textSecondary),
            ),
            if (result.rank == 1)
              _Banner(
                icon: Icons.emoji_events_rounded,
                color: AppColors.gold,
                title: isDaily ? tr('topOfToday') : tr('youreNumberOne'),
                message: tr('youreNumberOneMessage'),
              )
            else if (result.isPersonalBest)
              _Banner(
                icon: Icons.auto_awesome_rounded,
                color: AppColors.gold,
                title: tr('newPersonalBest'),
                message: tr('newPersonalBestMessage'),
              ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: StatTile(
                    icon: Icons.check_circle_outline,
                    iconColor: AppColors.success,
                    value: '${result.score}/${result.total}',
                    label: tr('correctLabel'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: StatTile(
                    icon: Icons.local_fire_department_rounded,
                    iconColor: AppColors.danger,
                    value: '${result.bestStreak}',
                    label: tr('bestStreakLabel'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: StatTile(
                    icon: Icons.leaderboard_outlined,
                    iconColor: AppColors.primary,
                    value: result.rank == null ? '—' : '#${result.rank}',
                    label: isDaily ? tr('todayRankLabel') : tr('yourRankLabel'),
                  ),
                ),
              ],
            ),
            if (missed.isNotEmpty) ...[
              const SizedBox(height: 24),
              Text(
                tr('reviewMissed', {'n': missed.length}),
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              for (final answer in missed)
                if (questionsById[answer.questionId] != null)
                  _MissedQuestion(
                    question: questionsById[answer.questionId]!,
                    answer: answer,
                  ),
            ],
            const SizedBox(height: 24),
            if (isDaily)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.surfaceHigh,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Icon(Icons.event_available, color: AppColors.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        tr('dailyComeBack'),
                        style: TextStyle(
                          fontSize: 13.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              FilledButton.icon(
                onPressed: () =>
                    context.pushReplacement('/games/play', extra: args.launch),
                icon: const Icon(Icons.replay_rounded),
                label: Text(tr('playAgain')),
              ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => context.push(
                isDaily ? '/leaderboard?board=today' : '/leaderboard',
              ),
              icon: const Icon(Icons.leaderboard_outlined),
              label: Text(tr('viewLeaderboard')),
            ),
          ],
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.icon,
    required this.color,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 26),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    message,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One missed question: what was asked, what the player picked (or that time
/// ran out) and the right answer.
class _MissedQuestion extends StatelessWidget {
  const _MissedQuestion({required this.question, required this.answer});

  final GameQuestion question;
  final AnswerResult answer;

  String? _choiceText(int? id) =>
      question.choices.where((c) => c.id == id).firstOrNull?.text;

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    final picked = _choiceText(answer.selectedChoiceId);
    final correct = _choiceText(answer.correctChoiceId) ?? '';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            question.text,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          _AnswerLine(
            icon: picked == null ? Icons.timer_off_outlined : Icons.close,
            color: AppColors.danger,
            text: picked == null
                ? tr('timeUp')
                : tr('yourAnswerIs', {'answer': picked}),
          ),
          const SizedBox(height: 4),
          _AnswerLine(
            icon: Icons.check,
            color: AppColors.success,
            text: tr('correctAnswerIs', {'answer': correct}),
          ),
        ],
      ),
    );
  }
}

class _AnswerLine extends StatelessWidget {
  const _AnswerLine({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
          ),
        ),
      ],
    );
  }
}
