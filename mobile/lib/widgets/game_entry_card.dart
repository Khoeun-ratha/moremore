import 'package:flutter/material.dart';

import '../l10n/l10n_extension.dart';

/// A game mode on the Game tab: a gradient card with the mode's icon, a short
/// description and a "Play" pill. When [done] is set (today's Daily Challenge
/// already played) the pill shows that text instead and the card is muted.
class GameEntryCard extends StatelessWidget {
  const GameEntryCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.icon = Icons.bolt_rounded,
    this.colors = warm,
    this.done,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final IconData icon;
  final List<Color> colors;

  /// Text for the pill when the mode can't be played right now.
  final String? done;

  /// Quick Challenge: warm orange to pink.
  static const warm = [Color(0xFFFFB547), Color(0xFFF2709C)];

  /// Daily Challenge: brand blue with a gold glow.
  static const daily = [Color(0xFF0F62FE), Color(0xFF0A3FAB)];

  /// Course Challenge: green.
  static const course = [Color(0xFF12B76A), Color(0xFF0B7F62)];

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(20);
    final isDone = done != null;
    final accent = colors.last;
    return Semantics(
      button: true,
      label: '$title. $subtitle',
      excludeSemantics: true,
      child: Opacity(
        opacity: isDone ? 0.78 : 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: [
              BoxShadow(
                color: colors.first.withValues(alpha: isDone ? 0.12 : 0.32),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: radius,
            clipBehavior: Clip.antiAlias,
            child: Ink(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: colors,
                ),
                borderRadius: radius,
              ),
              child: InkWell(
                onTap: onTap,
                splashColor: Colors.white24,
                highlightColor: Colors.white10,
                child: Stack(
                  children: [
                    // Soft decorative icon, purely visual.
                    Positioned(
                      right: -18,
                      top: -22,
                      child: Icon(
                        icon,
                        size: 120,
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.24),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(icon, color: Colors.white, size: 28),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  subtitle,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    height: 1.3,
                                    color: Colors.white.withValues(alpha: 0.92),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: isDone
                                  ? Colors.white.withValues(alpha: 0.22)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  isDone
                                      ? Icons.check_rounded
                                      : Icons.play_arrow_rounded,
                                  size: 18,
                                  color: isDone ? Colors.white : accent,
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  done ?? context.tr('gamePlay'),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: isDone ? Colors.white : accent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
