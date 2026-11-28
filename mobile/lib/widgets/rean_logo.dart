import 'package:flutter/material.dart';

/// The Rean+ app icon (white R with a gold plus on brand blue), from
/// assets/brand/rean_icon.png — the same artwork as the launcher icon.
class ReanLogo extends StatelessWidget {
  const ReanLogo({super.key, this.size = 84, this.shadowColor});

  final double size;

  /// Glow under the icon; null for none.
  final Color? shadowColor;

  @override
  Widget build(BuildContext context) {
    final shadow = shadowColor;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.24),
        boxShadow: shadow == null
            ? null
            : [
                BoxShadow(
                  color: shadow,
                  blurRadius: size * 0.25,
                  offset: Offset(0, size * 0.1),
                ),
              ],
      ),
      child: Image.asset(
        'assets/brand/rean_icon.png',
        width: size,
        height: size,
        filterQuality: FilterQuality.medium,
        semanticLabel: 'Rean+',
      ),
    );
  }
}
