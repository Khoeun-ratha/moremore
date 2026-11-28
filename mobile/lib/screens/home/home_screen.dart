import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../api/api_error.dart';
import '../../api/api_services.dart';
import '../../l10n/l10n_extension.dart';
import '../../models/course.dart';
import '../../models/lesson.dart';
import '../../models/progress.dart';
import '../../state/auth_store.dart';
import '../../state/learning_events.dart';
import '../../theme/app_theme.dart';
import '../../utils/media.dart';
import '../../widgets/course_card.dart';
import '../../widgets/error_view.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/stat_tile.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  OverallProgress? _progress;
  List<Course>? _recommended;
  Lesson? _nextLesson;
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
      final api = context.read<ApiServices>();
      final results = await Future.wait([
        api.progress.me(),
        api.courses.recommended(),
      ]);
      final progress = results[0] as OverallProgress;
      Lesson? nextLesson;
      final inProgress =
          progress.courses
              .where((c) => c.percentage > 0 && c.percentage < 100)
              .toList()
            ..sort((a, b) => b.percentage.compareTo(a.percentage));
      if (inProgress.isNotEmpty) {
        try {
          final lessons = await api.lessons.listForCourse(
            inProgress.first.courseId,
          );
          nextLesson = lessons.firstWhere(
            (l) => !l.completed,
            orElse: () => lessons.last,
          );
        } catch (_) {
          // Best-effort: falls back to opening the course page instead of the exact lesson.
        }
      }
      if (!mounted) return;
      setState(() {
        _error = null;
        _progress = progress;
        _recommended = results[1] as List<Course>;
        _nextLesson = nextLesson;
      });
    } catch (e) {
      // A failed background refresh keeps showing what is already loaded.
      if (mounted && !(silent && _progress != null)) {
        setState(() => _error = extractErrorMessage(context, e));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _greeting(String Function(String) tr) {
    final hour = DateTime.now().hour;
    if (hour < 12) return tr('greetingMorning');
    if (hour < 18) return tr('greetingAfternoon');
    return tr('greetingEvening');
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    final user = context.watch<AuthStore>().user;
    final name = user?.fullName.trim() ?? '';
    final firstName = name.isEmpty ? '' : name.split(' ').first;
    final initial = firstName.isEmpty ? 'U' : firstName[0].toUpperCase();

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: _HomeHeaderDelegate.statusBarStyle,
      child: Scaffold(
        body: RefreshIndicator(
          edgeOffset: MediaQuery.paddingOf(context).top + 64,
          onRefresh: () => _load(silent: true),
          child: CustomScrollView(
            slivers: [
              SliverPersistentHeader(
                pinned: true,
                delegate: _HomeHeaderDelegate(
                  topPadding: MediaQuery.paddingOf(context).top,
                  greeting: _greeting(tr),
                  name: name.isEmpty ? tr('welcomeBack') : name,
                  initial: initial,
                  avatarUrl: user?.avatarUrl,
                  searchHint: tr('searchCourses'),
                  onAvatarTap: () => context.go('/profile'),
                  onSearchTap: () => context.go('/courses'),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 20)),
              _buildContent(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContent() {
    if (_loading) {
      return const SliverFillRemaining(
        child: SkeletonList(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 24),
          spacing: 12,
          children: [
            Row(
              children: [
                Expanded(child: _StatTileSkeleton()),
                SizedBox(width: 10),
                Expanded(child: _StatTileSkeleton()),
                SizedBox(width: 10),
                Expanded(child: _StatTileSkeleton()),
              ],
            ),
            SizedBox(height: 8),
            Shimmer(child: SkeletonBox(width: 170, height: 16)),
            CourseCardSkeleton(),
            CourseCardSkeleton(),
            CourseCardSkeleton(),
          ],
        ),
      );
    }
    if (_error != null) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: ErrorView(message: _error!, onRetry: _load),
      );
    }

    final tr = context.tr;
    final progress = _progress!;
    final recommended = _recommended!;
    final enrolled = progress.courses.where((c) => c.percentage > 0).toList();
    final completedCount = enrolled.where((c) => c.percentage >= 100).length;
    final inProgress = enrolled.where((c) => c.percentage < 100).toList()
      ..sort((a, b) => b.percentage.compareTo(a.percentage));
    final continueCourse = inProgress.isEmpty ? null : inProgress.first;

    if (enrolled.isEmpty && recommended.isEmpty) {
      return SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        sliver: SliverList(
          delegate: SliverChildListDelegate([
            _buildStatsRow(
              enrolled.length,
              completedCount,
              progress.enrolledPercentage,
            ),
            const SizedBox(height: 20),
            _buildEmptyState(),
          ]),
        ),
      );
    }

    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      sliver: SliverList(
        delegate: SliverChildListDelegate([
          _buildStatsRow(
            enrolled.length,
            completedCount,
            progress.enrolledPercentage,
          ),
          const SizedBox(height: 20),
          if (continueCourse != null) ...[
            _buildContinueLearningCard(continueCourse, _nextLesson),
            const SizedBox(height: 28),
          ],
          if (enrolled.isNotEmpty) ...[
            _sectionHeader(
              tr('enrolledCourses'),
              onSeeAll: () => context.go('/progress'),
              seeAllLabel: tr('seeAll'),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 126,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                itemCount: enrolled.length,
                separatorBuilder: (context, index) => const SizedBox(width: 12),
                itemBuilder: (context, index) =>
                    _buildEnrolledCard(enrolled[index]),
              ),
            ),
            const SizedBox(height: 28),
          ],
          if (recommended.isNotEmpty) ...[
            _sectionHeader(
              tr('recommendedForYou'),
              onSeeAll: () => context.go('/courses'),
              seeAllLabel: tr('seeAll'),
            ),
            const SizedBox(height: 12),
            ...recommended.map(
              (course) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: CourseCard(
                  course: course,
                  onTap: () => context.push('/courses/${course.id}'),
                ),
              ),
            ),
          ],
        ]),
      ),
    );
  }

  Widget _buildEmptyState() {
    final tr = context.tr;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: const BoxDecoration(
                color: AppColors.surfaceHigh,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.explore_outlined,
                size: 32,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              tr('startLearningSomethingNew'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              tr('browseCatalogHint'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => context.go('/courses'),
              child: Text(tr('browseCourses')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatsRow(
    int enrolledCount,
    int completedCount,
    double overallPercentage,
  ) {
    final tr = context.tr;
    return Row(
      children: [
        Expanded(
          child: StatTile(
            icon: Icons.menu_book_outlined,
            iconColor: AppColors.primary,
            value: '$enrolledCount',
            label: tr('statEnrolled'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: StatTile(
            icon: Icons.check_circle_outline,
            iconColor: AppColors.success,
            value: '$completedCount',
            label: tr('statCompleted'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: StatTile(
            icon: Icons.trending_up,
            iconColor: AppColors.warning,
            value: '${overallPercentage.toStringAsFixed(0)}%',
            label: tr('statOverall'),
          ),
        ),
      ],
    );
  }

  Widget _sectionHeader(
    String title, {
    VoidCallback? onSeeAll,
    String seeAllLabel = '',
  }) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
      ),
      if (onSeeAll != null)
        GestureDetector(
          onTap: onSeeAll,
          child: Text(
            seeAllLabel,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.primaryHigh,
            ),
          ),
        ),
    ],
  );

  Widget _buildContinueLearningCard(CourseProgress course, Lesson? nextLesson) {
    final tr = context.tr;
    final next = nextLesson;
    final showNextLesson = next != null && next.courseId == course.courseId;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primary, AppColors.primaryHigh],
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.28),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: const BoxDecoration(
                  color: Colors.white24,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.play_arrow_rounded,
                  size: 18,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                tr('continueLearningLabel'),
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            course.courseTitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 19,
              fontWeight: FontWeight.w700,
              height: 1.25,
            ),
          ),
          if (showNextLesson) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.play_arrow_rounded,
                    size: 14,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      tr('nextLessonLabel', {'title': next.title}),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: (course.percentage / 100).clamp(0, 1),
              minHeight: 8,
              backgroundColor: Colors.white24,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            tr('lessonsCompletePercent', {
              'completed': course.completedLessons,
              'total': course.totalLessons,
              'pct': course.percentage.toStringAsFixed(0),
            }),
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: AppColors.primaryHigh,
              ),
              onPressed: () => showNextLesson
                  ? context.push('/lessons/${next.id}')
                  : context.push('/courses/${course.courseId}'),
              child: Text(
                showNextLesson
                    ? tr('resumeLessonN', {'n': next.orderIndex + 1})
                    : tr('resume'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEnrolledCard(CourseProgress course) {
    final percentage = (course.percentage / 100).clamp(0, 1).toDouble();
    final completed = course.percentage >= 100;
    return SizedBox(
      width: 172,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Material(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => context.push('/courses/${course.courseId}'),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                  boxShadow: const [
                    BoxShadow(
                      color: AppColors.shadow,
                      blurRadius: 12,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        SizedBox(
                          width: 40,
                          height: 40,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              CircularProgressIndicator(
                                value: percentage,
                                strokeWidth: 3.5,
                                backgroundColor: AppColors.surfaceHigh,
                                color: course.percentage >= 100
                                    ? AppColors.success
                                    : AppColors.primary,
                              ),
                              Text(
                                '${course.percentage.toStringAsFixed(0)}%',
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            context.tr('lessonsCountShort', {
                              'n':
                                  '${course.completedLessons}/${course.totalLessons}',
                            }),
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      course.courseTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (completed)
            Positioned(
              top: -6,
              right: -6,
              child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: AppColors.success,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.success.withValues(alpha: 0.4),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.emoji_events,
                  color: Colors.white,
                  size: 13,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _StatTileSkeleton extends StatelessWidget {
  const _StatTileSkeleton();

  @override
  Widget build(BuildContext context) {
    return const SkeletonCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SkeletonBox(width: 34, height: 34, radius: 17),
          SizedBox(height: 14),
          SkeletonBox(width: 36, height: 20),
          SizedBox(height: 8),
          SkeletonBox(width: 64, height: 11),
        ],
      ),
    );
  }
}

/// The dashboard's hero header: a gradient panel running under the status bar
/// with the greeting, avatar and a search shortcut, shrinking into a slim
/// pinned bar with just the name and avatar as the page scrolls.
class _HomeHeaderDelegate extends SliverPersistentHeaderDelegate {
  _HomeHeaderDelegate({
    required this.topPadding,
    required this.greeting,
    required this.name,
    required this.initial,
    required this.avatarUrl,
    required this.searchHint,
    required this.onAvatarTap,
    required this.onSearchTap,
  });

  final double topPadding;
  final String greeting;
  final String name;
  final String initial;
  final String? avatarUrl;
  final String searchHint;
  final VoidCallback onAvatarTap;
  final VoidCallback onSearchTap;

  /// White status-bar icons over the purple header.
  static const statusBarStyle = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
  );

  static const double _collapsedHeight = 64;
  static const double _expandedHeight = 178;
  static const double _radius = 32;

  @override
  double get minExtent => topPadding + _collapsedHeight;

  @override
  double get maxExtent => topPadding + _expandedHeight;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final range = maxExtent - minExtent;
    final expanded = (1 - shrinkOffset / range).clamp(0.0, 1.0);
    final radius = _radius * expanded + 16 * (1 - expanded);
    final shape = BorderRadius.vertical(bottom: Radius.circular(radius));

    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primaryLight, AppColors.primary, AppColors.primaryHigh],
          stops: [0, 0.45, 1],
        ),
        borderRadius: shape,
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.3),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: shape,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Soft decorative circles give the panel depth.
            Positioned(top: -60, right: -40, child: _circle(190, 0.10)),
            Positioned(
              top: topPadding + 70,
              right: 90,
              child: _circle(70, 0.08),
            ),
            Positioned(bottom: -70, left: -30, child: _circle(160, 0.07)),
            // Expanded: greeting, name, avatar and the search shortcut.
            Positioned(
              left: 20,
              right: 20,
              top: topPadding + 14 - shrinkOffset * 0.4,
              child: Opacity(
                opacity: Curves.easeIn.transform(expanded),
                child: IgnorePointer(
                  ignoring: expanded < 0.5,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      _greetingIcon(),
                                      size: 16,
                                      color: const Color(0xFFFFD66B),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      greeting,
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        color: Colors.white70,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                    height: 1.15,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          _avatar(54),
                        ],
                      ),
                      const SizedBox(height: 22),
                      _searchBar(),
                    ],
                  ),
                ),
              ),
            ),
            // Collapsed: a slim bar with just the name and avatar.
            Positioned(
              left: 20,
              right: 20,
              top: topPadding,
              height: _collapsedHeight,
              child: Opacity(
                opacity: Curves.easeIn.transform(1 - expanded),
                child: IgnorePointer(
                  ignoring: expanded >= 0.5,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      _avatar(38),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _greetingIcon() {
    final hour = DateTime.now().hour;
    if (hour < 12) return Icons.wb_sunny_rounded;
    if (hour < 18) return Icons.wb_cloudy_rounded;
    return Icons.nightlight_round;
  }

  Widget _circle(double size, double alpha) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: Colors.white.withValues(alpha: alpha),
    ),
  );

  Widget _avatar(double size) {
    final hasImage = avatarUrl != null && avatarUrl!.isNotEmpty;
    return Material(
      color: Colors.transparent,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onAvatarTap,
        child: Container(
          width: size,
          height: size,
          padding: const EdgeInsets.all(2.5),
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 10,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.primaryHigh,
              shape: BoxShape.circle,
              image: hasImage
                  ? DecorationImage(
                      image: NetworkImage(mediaUrl(avatarUrl)),
                      fit: BoxFit.cover,
                    )
                  : null,
            ),
            alignment: Alignment.center,
            child: hasImage
                ? null
                : Text(
                    initial,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: size * 0.38,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _searchBar() {
    return GestureDetector(
      onTap: onSearchTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Container(
            height: 50,
            padding: const EdgeInsets.only(left: 16, right: 9),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                const Icon(Icons.search_rounded, color: Colors.white),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    searchHint,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 14.5,
                    ),
                  ),
                ),
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.arrow_forward_rounded,
                    size: 18,
                    color: AppColors.primaryHigh,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _HomeHeaderDelegate oldDelegate) {
    return oldDelegate.topPadding != topPadding ||
        oldDelegate.greeting != greeting ||
        oldDelegate.name != name ||
        oldDelegate.initial != initial ||
        oldDelegate.avatarUrl != avatarUrl ||
        oldDelegate.searchHint != searchHint;
  }
}
