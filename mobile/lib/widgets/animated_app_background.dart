import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

/// The soft, slowly drifting backdrop painted behind every screen.
///
/// Installed once in `MaterialApp.builder`, so it sits under all routes and
/// keeps animating across navigation instead of restarting per screen.
/// Scaffolds are transparent (see [AppTheme]) so it shows through. Honors
/// the OS "remove animations" setting by holding still.
class AnimatedAppBackground extends StatefulWidget {
  const AnimatedAppBackground({super.key, required this.child});

  final Widget child;

  @override
  State<AnimatedAppBackground> createState() => _AnimatedAppBackgroundState();
}

class _AnimatedAppBackgroundState extends State<AnimatedAppBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 28),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            painter: _BackdropPainter(_controller, AppColors.palette),
          ),
        ),
        // Screens without an AppBar (home, login) still get a legible status bar.
        AnnotatedRegion<SystemUiOverlayStyle>(
          value: AppTheme.statusBarStyle,
          child: widget.child,
        ),
      ],
    );
  }
}

/// Resting place and drift of one glow; its color comes from the palette.
class _Blob {
  const _Blob(this.radius, this.cx, this.cy, this.ax, this.ay, this.phase);

  /// Radius as a fraction of the screen's shorter side.
  final double radius;

  /// Resting center and drift amplitude, as fractions of width/height.
  final double cx, cy, ax, ay;
  final double phase;
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter(this.animation, this.palette) : super(repaint: animation);

  final Animation<double> animation;
  final AppPalette palette;

  // Aurora orbs: brand blue, indigo, gold (palette.orbs, in that order).
  static const _blobs = [
    _Blob(0.95, 0.05, 0.08, 0.10, 0.06, 0.0),
    _Blob(0.80, 0.98, 0.35, 0.08, 0.10, 1.7),
    _Blob(0.95, 0.40, 0.95, 0.09, 0.07, 3.4),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [palette.backgroundTop, palette.background, palette.backgroundBottom],
        ).createShader(rect),
    );

    final t = animation.value * 2 * math.pi;
    final unit = size.shortestSide;
    for (var i = 0; i < _blobs.length; i++) {
      final b = _blobs[i];
      final color = palette.orbs[i % palette.orbs.length];
      final center = Offset(
        size.width * (b.cx + b.ax * math.sin(t + b.phase)),
        size.height * (b.cy + b.ay * math.cos(t * 2 + b.phase)),
      );
      final r = unit * b.radius * (1 + 0.06 * math.sin(t * 3 + b.phase));
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: center, radius: r)),
      );
    }

    // A few tiny sparkles floating upward, for a sense of life.
    final dot = Paint()
      ..color = palette.primary.withValues(alpha: palette.brightness == Brightness.dark ? 0.22 : 0.10);
    for (var i = 0; i < 14; i++) {
      final seed = i * 0.6180339887;
      final x = (seed * 7.3 % 1) * size.width + math.sin(t * 2 + i) * 12;
      final y =
          (1 - ((animation.value * 2 + seed) % 1)) * (size.height + 40) - 20;
      canvas.drawCircle(Offset(x, y), 2.0 + (i % 3), dot);
    }
  }

  @override
  bool shouldRepaint(_BackdropPainter oldDelegate) =>
      oldDelegate.animation != animation || oldDelegate.palette != palette;
}
