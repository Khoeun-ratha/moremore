import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/l10n_extension.dart';
import '../theme/app_theme.dart';

/// Sweeps a soft highlight across its [child], whose opaque parts are the
/// placeholder shapes. Used for every loading state so a screen shows the
/// shape of what's coming instead of a lone spinner on an empty page.
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child});

  final Widget child;

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final t = _controller.value * 3 - 1;
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment(t - 1, -0.3),
            end: Alignment(t + 1, 0.3),
            colors: [
              AppColors.surfaceHigh,
              AppColors.isDark
                  ? const Color(0xFF1B2747)
                  : const Color(0xFFFAFBFE),
              AppColors.surfaceHigh,
            ],
            stops: const [0.35, 0.5, 0.65],
          ).createShader(bounds),
          child: child,
        );
      },
    );
  }
}

/// One placeholder shape. Only meaningful inside a [Shimmer].
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.radius = 8,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// Card-shaped frame for placeholder content, matching the real cards'
/// surface, border and corner radius.
class SkeletonCard extends StatelessWidget {
  const SkeletonCard({super.key, required this.child, this.height});

  final Widget child;
  final double? height;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Shimmer(child: child),
    );
  }
}

/// Placeholder in the shape of a [CourseCard].
class CourseCardSkeleton extends StatelessWidget {
  const CourseCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return const SkeletonCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SkeletonBox(width: 64, height: 64, radius: 12),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonBox(height: 15),
                SizedBox(height: 8),
                SkeletonBox(width: 150, height: 15),
                SizedBox(height: 10),
                SkeletonBox(height: 11),
                SizedBox(height: 6),
                SkeletonBox(width: 120, height: 11),
                SizedBox(height: 12),
                Row(
                  children: [
                    SkeletonBox(width: 80, height: 20, radius: 7),
                    SizedBox(width: 6),
                    SkeletonBox(width: 60, height: 20, radius: 7),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Placeholder in the shape of a progress row: icon, title, bar, caption.
class ProgressCardSkeleton extends StatelessWidget {
  const ProgressCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return const SkeletonCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SkeletonBox(width: 38, height: 38, radius: 19),
              SizedBox(width: 12),
              Expanded(child: SkeletonBox(height: 15)),
              SizedBox(width: 40),
            ],
          ),
          SizedBox(height: 14),
          SkeletonBox(height: 8, radius: 6),
          SizedBox(height: 10),
          SkeletonBox(width: 90, height: 11),
        ],
      ),
    );
  }
}

/// A scrollable column of placeholders. After a few seconds without data it
/// also explains the wait: the production backend sleeps when idle and the
/// first request after that can take up to a minute.
class SkeletonList extends StatefulWidget {
  const SkeletonList({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.all(16),
    this.spacing = 10,
  });

  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  final double spacing;

  @override
  State<SkeletonList> createState() => _SkeletonListState();
}

class _SkeletonListState extends State<SkeletonList> {
  static const _slowAfter = Duration(seconds: 5);

  Timer? _timer;
  bool _slow = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(_slowAfter, () {
      if (mounted) setState(() => _slow = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: widget.padding,
      physics: const NeverScrollableScrollPhysics(),
      children: [
        AnimatedSize(
          duration: AppMotion.fast,
          curve: AppMotion.curve,
          child: _slow
              ? Padding(
                  padding: EdgeInsets.only(bottom: widget.spacing + 4),
                  child: const ServerWakingNotice(),
                )
              : const SizedBox(width: double.infinity),
        ),
        for (var i = 0; i < widget.children.length; i++) ...[
          if (i > 0) SizedBox(height: widget.spacing),
          widget.children[i],
        ],
      ],
    );
  }
}

/// Friendly note shown while a slow first request wakes the backend.
class ServerWakingNotice extends StatelessWidget {
  const ServerWakingNotice({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.18)),
      ),
      child: Row(
        children: [
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              context.tr('serverWaking'),
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                color: AppColors.primaryHigh,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
