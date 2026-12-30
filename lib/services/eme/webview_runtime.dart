/// Age check for the WebView2 runtime that plays songs on Windows.
///
/// Widevine comes with the runtime, and license servers stop accepting old
/// Widevine versions. Spotify then answers every license request with 403,
/// whatever the song (issue #195: runtime 122, almost three years old). The
/// runtime normally updates itself, but on some systems its updates are off.
abstract final class WebViewRuntime {
  /// Microsoft's download page; the installer there covers x64 and ARM64.
  static final Uri downloadPage = Uri.parse(
    'https://developer.microsoft.com/microsoft-edge/webview2',
  );

  /// Version 122 came out on 2024-02-22, and a new one follows at least every
  /// four weeks.
  static const _referenceMajor = 122;
  static final _referenceDate = DateTime.utc(2024, 2, 22);
  static const _daysPerMajor = 28;

  /// About a year of versions. A runtime that updates itself is never this
  /// far behind, so the hint only shows where updates really stopped.
  static const _majorsAllowedBehind = 13;

  /// Whether [version] (such as `122.0.2365.59`) is more than about a year old
  /// at [now]. False when the version is missing or unreadable.
  static bool isOutdated(String? version, DateTime now) {
    final major = int.tryParse(version?.split('.').first ?? '');
    if (major == null) return false;
    final days = now.toUtc().difference(_referenceDate).inDays;
    final newest = _referenceMajor + days ~/ _daysPerMajor;
    return newest - major > _majorsAllowedBehind;
  }
}
