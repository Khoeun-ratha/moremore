import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../widgets/rean_logo.dart';

/// Shown while [AuthStore.restoreSession] checks for a persisted session.
/// Once restoration finishes, `_AppRoot` swaps this out for either the
/// login screen or the dashboard via the router's redirect logic.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            // Brand blue by day; the web's navy with a blue glow at night.
            colors: AppColors.isDark
                ? const [Color(0xFF12224A), Color(0xFF040915)]
                : const [Color(0xFF0F62FE), Color(0xFF0B4FD6)],
          ),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ReanLogo(
                size: 96,
                shadowColor: Colors.black.withValues(alpha: 0.2),
              ),
              const SizedBox(height: 24),
              const Text(
                'Rean+',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.2,
                ),
              ),
              const SizedBox(height: 48),
              const SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  backgroundColor: Colors.white24,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
