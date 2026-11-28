import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../api/api_error.dart';
import '../../api/api_services.dart';
import '../../api/games_api.dart' show dayStreak, gameDayKey;
import '../../l10n/l10n_extension.dart';
import '../../models/course.dart';
import '../../models/game.dart';
import '../../state/auth_store.dart';
import '../../state/learning_events.dart';
import '../../theme/app_theme.dart';
import '../../widgets/error_view.dart';
import '../../widgets/game_entry_card.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/stat_tile.dart';
import 'game_screen.dart' show formatPoints;

/// The Game tab: the player's stats, the three ways to play (Daily, Quick,
/// Course) and a live leaderboard preview.
class GameHomeScreen extends StatefulWidget {
  const GameHomeScreen({super.key});

  @override
  State<GameHomeScreen> createState() => _GameHomeScreenState();
}

class _GameHomeScreenState extends State<GameHomeScreen> {
  List<GameAttempt>? _attempts;
  List<LeaderboardEntry>? _leaderboard;
  bool _loading = true;
  String? _error;

  late final LearningEvents _events;

  @override
  void initState() {
    super.initState();
    _events = context.read<LearningEvents>()..addListener(_reloadQuietly);
    _load();
  }

  @override
  void dispose() {
    _events.removeListener(_reloadQuietly);
    super.dispose();
  }

  void _reloadQuietly() => _load(silent: true);

  /// [silent] refreshes in place (pull-to-refresh, or a round just finished)
  /// instead of swapping the page for a full-screen spinner.
  Future<void> _load({bool silent = false}) async {
    if (!silent || _attempts == null) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final api = context.read<ApiServices>().games;
      final results = await Future.wait([api.myAttempts(), api.leaderboard()]);
      if (mounted) {
        setState(() {
          _error = null;
          _attempts = results[0] as List<GameAttempt>;
          _leaderboard = results[1] as List<LeaderboardEntry>;
        });
      }
    } catch (e) {
      // A failed background refresh keeps showing what is already loaded.
      if (mounted && !(silent && _attempts != null)) {
        setState(() => _error = extractErrorMessage(context, e));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickCourse() async {
    final launch = await showModalBottomSheet<GameLaunch>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _CoursePickerSheet(),
    );
    if (launch != null && mounted) context.push('/games/play', extra: launch);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('gameHubTitle'))),
      body: SafeArea(child: _buildBody()),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const SkeletonList(
        children: [
          SkeletonCard(height: 96, child: SizedBox.expand()),
          SizedBox(height: 14),
          SkeletonCard(height: 88, child: SizedBox.expand()),
          SizedBox(height: 12),
          SkeletonCard(height: 88, child: SizedBox.expand()),
          SizedBox(height: 12),
          ProgressCardSkeleton(),
          ProgressCardSkeleton(),
        ],
      );
    }
    if (_error != null) return ErrorView(message: _error!, onRetry: _load);

    final tr = context.tr;
    final attempts = _attempts!;
    final leaderboard = _leaderboard!;
    final myUserId = context.watch<AuthStore>().user?.id;

    final bestPoints = attempts.isEmpty
        ? null
        : attempts.map((a) => a.points).reduce((a, b) => a > b ? a : b);
    final myRank = leaderboard.where((e) => e.userId == myUserId).firstOrNull;
    final streak = dayStreak(attempts);
    final today = gameDayKey();
    final dailyToday = attempts
        .where((a) => a.mode == GameMode.daily && a.day == today)
        .firstOrNull;

    return RefreshIndicator(
      onRefresh: () => _load(silent: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Row(
            children: [
              Expanded(
                child: StatTile(
                  icon: Icons.star_rounded,
                  iconColor: AppColors.gold,
                  value: bestPoints == null ? '—' : formatPoints(bestPoints),
                  label: tr('bestScoreLabel'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: StatTile(
                  icon: Icons.leaderboard_outlined,
                  iconColor: AppColors.primary,
                  value: myRank == null ? '—' : '#${myRank.rank}',
                  label: tr('yourRankLabel'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: StatTile(
                  icon: Icons.local_fire_department_rounded,
                  iconColor: AppColors.danger,
                  value: trDays(context, streak),
                  label: tr('dayStreakLabel'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          _SectionTitle(tr('playSectionHeader')),
          const SizedBox(height: 12),
          GameEntryCard(
            title: tr('dailyChallenge'),
            subtitle: dailyToday == null
                ? tr('dailyChallengeSubtitle')
                : tr('dailyDoneSubtitle', {
                    'points': formatPoints(dailyToday.points),
                  }),
            icon: Icons.today_rounded,
            colors: GameEntryCard.daily,
            done: dailyToday == null ? null : tr('doneLabel'),
            onTap: dailyToday == null
                ? () => context.push('/games/play', extra: const GameLaunch.daily())
                : () => context.push('/leaderboard?board=today'),
          ),
          const SizedBox(height: 12),
          GameEntryCard(
            title: tr('quickChallenge'),
            subtitle: tr('quickChallengeSubtitle'),
            onTap: () =>
                context.push('/games/play', extra: const GameLaunch.quick()),
          ),
          const SizedBox(height: 12),
          GameEntryCard(
            title: tr('courseChallenge'),
            subtitle: tr('courseChallengeSubtitle'),
            icon: Icons.menu_book_rounded,
            colors: GameEntryCard.course,
            onTap: _pickCourse,
          ),
          const SizedBox(height: 12),
          _HowScoringWorks(),
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _SectionTitle(tr('leaderboardTitle')),
              TextButton(
                onPressed: () => context.push('/leaderboard'),
                child: Text(tr('seeAll')),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (leaderboard.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 28),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
              ),
              child: Center(
                child: Text(
                  tr('noLeaderboardEntries'),
                  style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                ),
              ),
            )
          else
            for (final entry in leaderboard.take(5))
              LeaderboardRow(entry: entry, isMe: entry.userId == myUserId),
        ],
      ),
    );
  }
}

/// "3 days" style value for the day-streak tile.
String trDays(BuildContext context, int days) =>
    days == 0 ? '0' : context.trPlural('daysCount', days, {'n': days});

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w700,
      color: AppColors.textPrimary,
    ),
  );
}

/// A short, expandable explanation of how points are earned.
class _HowScoringWorks extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          leading: Icon(Icons.help_outline_rounded, color: AppColors.primary),
          title: Text(
            tr('howScoringWorks'),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final key in [
              'scoringRuleTime',
              'scoringRuleCorrect',
              'scoringRuleSpeed',
              'scoringRuleStreak',
              'scoringRuleDaily',
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 7, right: 8),
                      child: Icon(Icons.circle, size: 6, color: AppColors.gold),
                    ),
                    Expanded(
                      child: Text(
                        tr(key),
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: AppColors.textSecondary,
                        ),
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

/// One row on a leaderboard: medal or rank, name, points and accuracy.
class LeaderboardRow extends StatelessWidget {
  const LeaderboardRow({super.key, required this.entry, required this.isMe});

  final LeaderboardEntry entry;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    final medalColor = switch (entry.rank) {
      1 => const Color(0xFFD4AF37),
      2 => const Color(0xFFA8A8A8),
      3 => const Color(0xFFB08D57),
      _ => null,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: isMe
              ? AppColors.primary.withValues(alpha: 0.08)
              : AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isMe ? AppColors.primary : AppColors.border,
            width: isMe ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 30,
              child: medalColor != null
                  ? Icon(Icons.emoji_events_rounded, size: 22, color: medalColor)
                  : Text(
                      '#${entry.rank}',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textSecondary,
                      ),
                    ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                entry.fullName,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: isMe ? FontWeight.w700 : FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatPoints(entry.points),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primaryHigh,
                  ),
                ),
                Text(
                  '${entry.score}/${entry.total}',
                  style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Lets the player pick which course a Course Challenge draws from.
class _CoursePickerSheet extends StatefulWidget {
  const _CoursePickerSheet();

  @override
  State<_CoursePickerSheet> createState() => _CoursePickerSheetState();
}

class _CoursePickerSheetState extends State<_CoursePickerSheet> {
  List<Course>? _courses;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final page = await context.read<ApiServices>().courses.list(
        pageSize: 200,
      );
      final courses = page.items..sort((a, b) => a.title.compareTo(b.title));
      if (mounted) setState(() => _courses = courses);
    } catch (e) {
      if (mounted) setState(() => _error = extractErrorMessage(context, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    final courses = _courses;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                tr('chooseCourseTitle'),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(20),
                child: ErrorView(message: _error!, onRetry: _load),
              )
            else if (courses == null)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: courses.length,
                  itemBuilder: (context, i) {
                    final course = courses[i];
                    return ListTile(
                      leading: Icon(
                        Icons.menu_book_rounded,
                        color: AppColors.success,
                      ),
                      title: Text(course.title),
                      subtitle: Text(course.category),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.pop(
                        context,
                        GameLaunch(
                          mode: GameMode.course,
                          courseId: course.id,
                          courseTitle: course.title,
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
