import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../router/app_page_transition.dart';

/// Shared animation timing so every screen transition, loading fade, and
/// micro-interaction in the app moves at the same speed — one "standard"
/// feel instead of each screen picking its own.
class AppMotion {
  AppMotion._();

  /// Screen-to-screen route transitions.
  static const routeDuration = Duration(milliseconds: 300);

  /// Loading-state -> content fades, list item entrances, small UI reveals.
  static const fast = Duration(milliseconds: 220);

  static const curve = Curves.easeOutCubic;
}

/// One complete set of app colors. [light] and [dark] mirror the Rean+ admin
/// website: the light theme of the eCrime-style palette, and its navy dark
/// theme (#040915 page, #0b1226 cards, #1e2a4d borders, blue and gold).
class AppPalette {
  const AppPalette({
    required this.brightness,
    required this.background,
    required this.backgroundTop,
    required this.backgroundBottom,
    required this.surface,
    required this.surfaceHigh,
    required this.border,
    required this.primary,
    required this.primaryHigh,
    required this.primaryLight,
    required this.primarySoft,
    required this.onPrimary,
    required this.gold,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.success,
    required this.warning,
    required this.danger,
    required this.shadow,
    required this.orbs,
  });

  final Brightness brightness;
  final Color background, backgroundTop, backgroundBottom;
  final Color surface, surfaceHigh, border;
  final Color primary, primaryHigh, primaryLight, primarySoft, onPrimary, gold;
  final Color textPrimary, textSecondary, textMuted;
  final Color success, warning, danger, shadow;

  /// Aurora glow colors behind every screen (brand blue, indigo, gold).
  final List<Color> orbs;

  static const light = AppPalette(
    brightness: Brightness.light,
    background: Color(0xFFF8FAFC),
    backgroundTop: Color(0xFFFFFFFF),
    backgroundBottom: Color(0xFFF1F5FB),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFF1F5FB),
    border: Color(0xFFE4E9F2),
    primary: Color(0xFF0F62FE),
    primaryHigh: Color(0xFF0B4FD6),
    primaryLight: Color(0xFF4D82FF),
    primarySoft: Color(0xFF84ADFF),
    onPrimary: Color(0xFFFFFFFF),
    gold: Color(0xFFC9962B),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF56627E),
    textMuted: Color(0xFF8A94AD),
    success: Color(0xFF12B76A),
    warning: Color(0xFFDB8A11),
    danger: Color(0xFFE5484D),
    shadow: Color(0x140F172A),
    orbs: [Color(0x617DAAFF), Color(0x4DAAA0FF), Color(0x38FFDD96)],
  );

  static const dark = AppPalette(
    brightness: Brightness.dark,
    background: Color(0xFF040915),
    backgroundTop: Color(0xFF050B1A),
    backgroundBottom: Color(0xFF040915),
    surface: Color(0xFF0B1226),
    surfaceHigh: Color(0xFF121B36),
    border: Color(0xFF1E2A4D),
    // Lifted blues: #0f62fe text on navy is too dim to read.
    primary: Color(0xFF3D78FF),
    primaryHigh: Color(0xFF7AA2FF),
    primaryLight: Color(0xFF4D82FF),
    primarySoft: Color(0xFF84ADFF),
    onPrimary: Color(0xFFFFFFFF),
    gold: Color(0xFFD4A84B),
    textPrimary: Color(0xFFF8FAFF),
    textSecondary: Color(0xFFA9B4D0),
    textMuted: Color(0xFF7581A3),
    success: Color(0xFF32D583),
    warning: Color(0xFFF5B841),
    danger: Color(0xFFF97066),
    shadow: Color(0x66000000),
    orbs: [Color(0x8C1E46BE), Color(0x8C464BB4), Color(0x80967328)],
  );
}

/// The colors in use right now. Screens read these everywhere; [use] swaps
/// the whole set when the theme changes (see `_AppRoot` in main.dart, which
/// then rebuilds every widget so nothing keeps the old colors).
class AppColors {
  AppColors._();

  static AppPalette _palette = AppPalette.light;
  static AppPalette get palette => _palette;
  static bool get isDark => _palette.brightness == Brightness.dark;

  /// Returns true when the palette actually changed.
  static bool use(Brightness brightness) {
    final next = brightness == Brightness.dark
        ? AppPalette.dark
        : AppPalette.light;
    if (identical(next, _palette)) return false;
    _palette = next;
    return true;
  }

  static Color get background => _palette.background;
  static Color get surface => _palette.surface;
  static Color get surfaceHigh => _palette.surfaceHigh;
  static Color get border => _palette.border;

  static Color get primary => _palette.primary;
  static Color get primaryHigh => _palette.primaryHigh;
  static Color get primaryLight => _palette.primaryLight;
  static Color get primarySoft => _palette.primarySoft;
  static Color get onPrimary => _palette.onPrimary;
  static Color get gold => _palette.gold;

  static Color get textPrimary => _palette.textPrimary;
  static Color get textSecondary => _palette.textSecondary;
  static Color get textMuted => _palette.textMuted;

  static Color get success => _palette.success;
  static Color get warning => _palette.warning;
  static Color get danger => _palette.danger;

  static Color get shadow => _palette.shadow;

  /// Blue for big colored areas behind white text (headers, banners). On the
  /// dark theme it stays the deep brand blue the web uses, not the lifted
  /// text blues, so white text keeps its contrast.
  static List<Color> get heroGradient => isDark
      ? const [Color(0xFF0F62FE), Color(0xFF0A3FAB)]
      : [primary, primaryHigh];

  /// Three-stop version of [heroGradient] (Home header).
  static List<Color> get heroGradient3 => isDark
      ? const [Color(0xFF2F6BFF), Color(0xFF0F62FE), Color(0xFF0A3FAB)]
      : [primaryLight, primary, primaryHigh];
}

class AppTheme {
  AppTheme._();

  /// See-through status bar, so the animated background runs edge to edge;
  /// icons dark on the light theme and light on the dark one.
  static SystemUiOverlayStyle get statusBarStyle => AppColors.isDark
      ? const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
        )
      : const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.dark,
          statusBarBrightness: Brightness.light,
        );

  /// Theme for the palette currently in [AppColors].
  static ThemeData get current {
    final colorScheme = ColorScheme(
      brightness: AppColors.palette.brightness,
      primary: AppColors.primary,
      onPrimary: AppColors.onPrimary,
      secondary: AppColors.primaryHigh,
      onSecondary: AppColors.onPrimary,
      error: AppColors.danger,
      onError: Colors.white,
      surface: AppColors.surface,
      onSurface: AppColors.textPrimary,
      surfaceContainerHighest: AppColors.surfaceHigh,
      outline: AppColors.border,
      outlineVariant: AppColors.border,
    );

    final base = ThemeData(useMaterial3: true, colorScheme: colorScheme);

    return base.copyWith(
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeThroughPageTransitionsBuilder(),
          TargetPlatform.iOS: FadeThroughPageTransitionsBuilder(),
          TargetPlatform.windows: FadeThroughPageTransitionsBuilder(),
          TargetPlatform.macOS: FadeThroughPageTransitionsBuilder(),
          TargetPlatform.linux: FadeThroughPageTransitionsBuilder(),
        },
      ),
      // Transparent so the app-wide AnimatedAppBackground shows through.
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: AppColors.background,
      dividerColor: AppColors.border,
      dividerTheme: DividerThemeData(
        color: AppColors.border,
        thickness: 1,
        space: 1,
      ),
      textTheme: base.textTheme.apply(
        bodyColor: AppColors.textPrimary,
        displayColor: AppColors.textPrimary,
      ),
      appBarTheme: AppBarTheme(
        systemOverlayStyle: statusBarStyle,
        backgroundColor: Colors.transparent,
        scrolledUnderElevation: 0,
        foregroundColor: AppColors.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: AppColors.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        color: AppColors.surface.withValues(alpha: 0.94),
        elevation: 4,
        margin: EdgeInsets.zero,
        shadowColor: AppColors.shadow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: AppColors.border.withValues(alpha: 0.7)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface.withValues(alpha: 0.85),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: AppColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: AppColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: AppColors.primary, width: 1.8),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: AppColors.danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: AppColors.danger, width: 1.8),
        ),
        prefixIconColor: AppColors.textMuted,
        suffixIconColor: AppColors.textMuted,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.isDark ? AppColors.surfaceHigh : AppColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.onPrimary,
          disabledBackgroundColor: AppColors.surfaceHigh,
          disabledForegroundColor: AppColors.textMuted,
          minimumSize: const Size.fromHeight(52),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          elevation: 3,
          shadowColor: AppColors.primary.withValues(alpha: 0.35),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.textPrimary,
          disabledForegroundColor: AppColors.textMuted,
          backgroundColor: AppColors.surface.withValues(alpha: 0.7),
          side: BorderSide(color: AppColors.border, width: 1.5),
          minimumSize: const Size.fromHeight(52),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: AppColors.primaryHigh),
      ),
      iconTheme: IconThemeData(color: AppColors.textPrimary),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: AppColors.primary,
        linearTrackColor: AppColors.surfaceHigh,
        circularTrackColor: AppColors.surfaceHigh,
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: AppColors.surfaceHigh,
        side: BorderSide(color: AppColors.border),
        labelStyle: TextStyle(
          color: AppColors.textSecondary,
          fontSize: 12,
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: AppColors.textSecondary,
        textColor: AppColors.textPrimary,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppColors.surface.withValues(alpha: 0.92),
        indicatorColor: AppColors.primary.withValues(alpha: 0.14),
        surfaceTintColor: Colors.transparent,
        elevation: 3,
        shadowColor: AppColors.shadow,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? AppColors.primaryHigh : AppColors.textSecondary,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? AppColors.primaryHigh : AppColors.textSecondary,
          );
        }),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        // Dark ink on the light theme; a raised navy card on the dark one.
        backgroundColor: AppColors.isDark
            ? const Color(0xFF1B2747)
            : AppColors.textPrimary,
        contentTextStyle: const TextStyle(color: Colors.white),
        actionTextColor: AppColors.primarySoft,
      ),
    );
  }
}
