import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../api/api_error.dart';
import '../../api/api_services.dart';
import '../../l10n/l10n_extension.dart';
import '../../models/progress.dart';
import '../../state/learning_events.dart';
import '../../theme/app_theme.dart';
import '../../widgets/error_view.dart';
import '../../widgets/skeleton.dart';

class ProgressScreen extends StatefulWidget {
  const ProgressScreen({super.key});

  @override
  State<ProgressScreen> createState() => _ProgressScreenState();
}

class _ProgressScreenState extends State<ProgressScreen> {
  OverallProgress? _progress;
  bool _loading = true;
  String? _error;
  bool _showNotStarted = false;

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

  /// [silent] refreshes in place (pull-to-refresh, or progress changing on
  /// another screen) instead of swapping the page for a full-screen spinner.
  Future<void> _load({bool silent = false}) async {
    if (!silent || _progress == null) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final progress = await context.read<ApiServices>().progress.me();
      if (mounted) {
        setState(() {
          _progress = progress;
          _error = null;
        });
      }
    } catch (e) {
      // A failed background refresh keeps showing what is already loaded.
      if (mounted && !(silent && _progress != null)) {
        setState(() => _error = extractErrorMessage(context, e));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('progressTitle'))),
      body: AnimatedSwitcher(
        duration: AppMotion.fast,
        switchInCurve: AppMotion.curve,
        switchOutCurve: AppMotion.curve,
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    final tr = context.tr;
    if (_loading) {
      return const SkeletonList(
        children: [
          SkeletonCard(height: 132, child: SizedBox.expand()),
          SizedBox(height: 14),
          ProgressCardSkeleton(),
          ProgressCardSkeleton(),
          ProgressCardSkeleton(),
          ProgressCardSkeleton(),
        ],
      );
    }
    if (_error != null) return ErrorView(message: _error!, onRetry: _load);

    final progress = _progress!;
    if (progress.courses.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.bar_chart_rounded,
                size: 40,
                color: AppColors.textMuted,
              ),
              const SizedBox(height: 12),
              Text(
                tr('enrollToTrackProgress'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      );
    }

    // Same definitions as the Home stats: a course counts as started once any
    // lesson in it is complete. The API lists every course, so the untouched
    // ones are tucked away instead of burying the ones being learned.
    final inProgress =
        progress.courses
            .where((c) => c.percentage > 0 && c.percentage < 100)
            .toList()
          ..sort((a, b) => b.percentage.compareTo(a.percentage));
    final completed = progress.courses
        .where((c) => c.percentage >= 100)
        .toList();
    final notStarted = progress.courses
        .where((c) => c.percentage <= 0)
        .toList();
    final nothingStarted = inProgress.isEmpty && completed.isEmpty;
    final showNotStarted = _showNotStarted || nothingStarted;

    return RefreshIndicator(
      onRefresh: () => _load(silent: true),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildOverallCard(progress, inProgress.length, completed.length),
          if (nothingStarted) ...[
            const SizedBox(height: 16),
            Text(
              tr('nothingStartedYet'),
              style: const TextStyle(
                fontSize: 13.5,
                height: 1.4,
                color: AppColors.textSecondary,
              ),
            ),
          ],
          if (inProgress.isNotEmpty) ...[
            _sectionHeader(
              tr('progressInProgress'),
              inProgress.length,
              AppColors.primary,
            ),
            ...inProgress.map(_buildCourseCard),
          ],
          if (completed.isNotEmpty) ...[
            _sectionHeader(
              tr('progressCompleted'),
              completed.length,
              AppColors.success,
            ),
            ...completed.map(_buildCourseCard),
          ],
          if (notStarted.isNotEmpty) ...[
            _sectionHeader(
              tr('progressNotStarted'),
              notStarted.length,
              AppColors.textMuted,
            ),
            if (showNotStarted) ...notStarted.map(_buildCourseCard),
            if (!nothingStarted)
              TextButton.icon(
                onPressed: () =>
                    setState(() => _showNotStarted = !_showNotStarted),
                icon: Icon(
                  _showNotStarted
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                ),
                label: Text(
                  _showNotStarted
                      ? tr('hideNotStarted')
                      : tr('showNotStarted', {'count': notStarted.length}),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _sectionHeader(String title, int count, Color color) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 24, 2, 10),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '$count',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: color == AppColors.textMuted
                    ? AppColors.textSecondary
                    : color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOverallCard(
    OverallProgress progress,
    int startedCount,
    int completedCount,
  ) {
    final tr = context.tr;
    final percentage = (progress.enrolledPercentage / 100)
        .clamp(0, 1)
        .toDouble();
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.primary, AppColors.primaryHigh],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: AppColors.shadow,
            blurRadius: 20,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('overallProgressLabel'),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tr('progressSummary', {
                        'started': startedCount,
                        'completed': completedCount,
                      }),
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '${progress.enrolledPercentage.toStringAsFixed(0)}%',
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: percentage,
              minHeight: 10,
              backgroundColor: Colors.white.withValues(alpha: 0.25),
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCourseCard(CourseProgress course) {
    final tr = context.tr;
    final completed = course.percentage >= 100;
    final iconBg = completed
        ? AppColors.success.withValues(alpha: 0.15)
        : AppColors.primary.withValues(alpha: 0.15);
    final iconColor = completed ? AppColors.success : AppColors.primaryHigh;
    final barColor = completed ? AppColors.success : AppColors.primary;
    final percentage = (course.percentage / 100).clamp(0, 1).toDouble();

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => context.push('/courses/${course.courseId}'),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: iconBg,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        completed
                            ? Icons.check_circle
                            : Icons.menu_book_outlined,
                        color: iconColor,
                        size: 19,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        course.courseTitle,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right,
                      size: 20,
                      color: AppColors.textSecondary,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: percentage,
                          minHeight: 8,
                          backgroundColor: AppColors.surfaceHigh,
                          color: barColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '${course.percentage.toStringAsFixed(0)}%',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: barColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  tr('lessonsOfTotal', {
                    'completed': course.completedLessons,
                    'total': course.totalLessons,
                  }),
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
