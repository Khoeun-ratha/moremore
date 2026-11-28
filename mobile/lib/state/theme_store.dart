import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The learner's appearance choice: follow the phone (default), or always
/// light / always dark. Persisted across launches like [LocaleStore].
class ThemeStore extends ChangeNotifier {
  ThemeStore() {
    _restore();
  }

  static const _storageKey = 'app_theme_mode';
  final _storage = const FlutterSecureStorage();

  ThemeMode _mode = ThemeMode.system;
  ThemeMode get mode => _mode;

  Future<void> _restore() async {
    final saved = await _storage.read(key: _storageKey);
    final mode = ThemeMode.values.where((m) => m.name == saved).firstOrNull;
    if (mode != null && mode != _mode) {
      _mode = mode;
      notifyListeners();
    }
  }

  Future<void> setMode(ThemeMode mode) async {
    if (mode == _mode) return;
    _mode = mode;
    notifyListeners();
    if (mode == ThemeMode.system) {
      await _storage.delete(key: _storageKey);
    } else {
      await _storage.write(key: _storageKey, value: mode.name);
    }
  }

  /// The brightness to draw with, given the phone's own setting.
  Brightness resolve(Brightness platform) => switch (_mode) {
    ThemeMode.light => Brightness.light,
    ThemeMode.dark => Brightness.dark,
    ThemeMode.system => platform,
  };
}
