/// App-wide configuration, overridable at build/run time with --dart-define.
///
/// Data and sign-in go straight to Firebase (see firebase_options.dart and
/// api/firebase_db.dart); there is no API server. [webOrigin] is the Firebase
/// Hosting site, which serves course media (`/media/...`) and the privacy page.
class AppConfig {
  static const webOrigin = String.fromEnvironment(
    'WEB_ORIGIN',
    defaultValue: 'https://more-more-a4ee3.web.app',
  );

  /// Kept for media URLs like `/media/videos/xyz.mp4` stored in courses.
  static String get apiOrigin => webOrigin;

  /// Empty unless overridden via --dart-define=PRIVACY_POLICY_URL=...; when
  /// unset, [privacyPolicyUrl] falls back to the admin site's public page.
  static const _privacyPolicyUrlOverride = String.fromEnvironment(
    'PRIVACY_POLICY_URL',
  );

  static String get privacyPolicyUrl => _privacyPolicyUrlOverride.isNotEmpty
      ? _privacyPolicyUrlOverride
      : '$webOrigin/privacy-policy';
}
