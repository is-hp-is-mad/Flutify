/// App info (used by the settings "About" page and the open-source licenses
/// page).
///
/// The version must match `version` in pubspec.yaml; checked by
/// `test/core/app_info_test.dart`.
class AppInfo {
  AppInfo._();

  static const String name = 'Flutify';
  static const String version = '1.0.0';
  static const int build = 1000;
  static const String _buildReleaseTag = String.fromEnvironment(
    'FLUTIFY_RELEASE_TAG',
    defaultValue: 'v1.0',
  );
  static const String releaseTag = _buildReleaseTag == ''
      ? 'v1.0'
      : _buildReleaseTag;

  /// "0.0.18 (18)"
  static String get displayVersion => '$version ($build)';
}
