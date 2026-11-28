import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'api/api_services.dart';
import 'firebase_options.dart';
import 'l10n/translations.dart';
import 'router/app_router.dart';
import 'screens/splash/splash_screen.dart';
import 'state/auth_store.dart';
import 'state/learning_events.dart';
import 'state/locale_store.dart';
import 'state/theme_store.dart';
import 'theme/app_theme.dart';
import 'widgets/animated_app_background.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const LearningPlatformApp());
}

class LearningPlatformApp extends StatelessWidget {
  const LearningPlatformApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthStore()..restoreSession()),
        ChangeNotifierProvider(create: (_) => LocaleStore()),
        ChangeNotifierProvider(create: (_) => ThemeStore()),
        ChangeNotifierProvider(create: (_) => Translations()),
        ChangeNotifierProvider(create: (_) => LearningEvents()),
      ],
      child: Provider<ApiServices>(
        create: (_) => ApiServices(),
        child: const _AppRoot(),
      ),
    );
  }
}

class _AppRoot extends StatefulWidget {
  const _AppRoot();

  @override
  State<_AppRoot> createState() => _AppRootState();
}

class _AppRootState extends State<_AppRoot> {
  late final GoRouter _router = buildAppRouter(context.read<AuthStore>());
  String? _loadedForLanguageCode;

  @override
  Widget build(BuildContext context) {
    final authStore = context.watch<AuthStore>();
    final localeStore = context.watch<LocaleStore>();
    final translations = context.watch<Translations>();
    final themeStore = context.watch<ThemeStore>();

    // Light or dark: the learner's choice, or the phone's setting. Colors are
    // read from AppColors all over the app, including inside widgets that
    // wouldn't otherwise rebuild, so a switch repaints the whole tree.
    final brightness = themeStore.resolve(
      MediaQuery.platformBrightnessOf(context),
    );
    if (AppColors.use(brightness)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _rebuildAll(context as Element);
      });
    }

    final wantedLanguageCode = localeStore.locale?.languageCode;
    if (!translations.isLoaded ||
        _loadedForLanguageCode != wantedLanguageCode) {
      _loadedForLanguageCode = wantedLanguageCode;
      translations.load(wantedLanguageCode);
    }

    if (authStore.isRestoring || !translations.isLoaded) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.current,
        builder: _withBackground,
        home: const SplashScreen(),
      );
    }

    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      title: 'Rean+',
      theme: AppTheme.current,
      builder: _withBackground,
      routerConfig: _router,
    );
  }
}

void _rebuildAll(Element element) {
  element.markNeedsBuild();
  element.visitChildren(_rebuildAll);
}

Widget _withBackground(BuildContext context, Widget? child) =>
    AnimatedAppBackground(child: child ?? const SizedBox.shrink());
