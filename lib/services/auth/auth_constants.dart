import 'dart:io';
import 'dart:math';

/// Constants and device identifiers for the Spotify auth path.
///
/// Desktop OAuth / AP use the Windows desktop profile; Web playback uses a
/// separate profile and token. The desktop version is used consistently for
/// client-token, User-Agent and the AP handshake / login.
class SpotifyAuthConstants {
  SpotifyAuthConstants._();

  static const bool _isWeb = bool.fromEnvironment('dart.library.js_util');

  /// client_id used by desktop OAuth (the same one used by the official
  /// desktop client / librespot OAuth, from librespot config.rs).
  static const String desktopClientId = '65b708073fc0480ea92a077233ca87bd';

  // Version info (Windows desktop client, matching Spotify.exe 1.3.1.234)
  static const String desktopVersion = '1.3.1.234.g59d6bf59';

  /// Numeric desktop version: major.minor.patch(2 digits).build(5 digits)
  /// concatenated, e.g. 1.3.1.234 -> 130100234.
  static const String desktopBuildNumber = '130100234';
  static const String desktopPlatform = 'Win32_x86_64';
  static const String desktopUserAgent =
      'Spotify/$desktopBuildNumber $desktopPlatform/0 (PC desktop)';

  // Endpoints
  /// Web player (open.spotify.com) identity: the client_id comes from the
  /// web-player frontend bundle, and the version from
  /// appServerConfig.clientVersion embedded in the home page (2026-10-23
  /// build).
  static const String webClientId = 'd8a5ed958d274c2e8ee717e6a4b0971d';
  static const String webClientVersion = '1.3.8.509.g26b6eac7300d';
  static const String webPlatform = 'WebPlayer';

  static const String windowsWebUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/154.0.0.0 Safari/537.36';
  static const String macosWebUserAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/154.0.0.0 Safari/537.36';
  static const String linuxWebUserAgent =
      'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/154.0.0.0 Safari/537.36';
  static const String androidWebUserAgent =
      'Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  static String get _currentOs => _isWeb ? 'windows' : Platform.operatingSystem;

  /// Returns the web browser UA for the current platform (kept in line with
  /// Rust `spotify_session::web_user_agent`).
  static String get webUserAgent => webUserAgentForPlatform(_currentOs);

  /// Returns the web browser UA for the given platform name (`android` /
  /// `ohos` / `macos` / `linux` / `windows`).
  static String webUserAgentForPlatform(String operatingSystem) =>
      switch (operatingSystem) {
        'android' || 'ohos' => androidWebUserAgent,
        'macos' => macosWebUserAgent,
        'linux' => linuxWebUserAgent,
        _ => windowsWebUserAgent,
      };

  /// Trimmed non-Chrome UA (used to fetch the `initialState` embedded in
  /// `open.spotify.com` podcast SSR pages); the OS still matches the current
  /// platform.
  static String get podcastUserAgent => podcastUserAgentForPlatform(_currentOs);

  static String podcastUserAgentForPlatform(String operatingSystem) =>
      switch (operatingSystem) {
        'android' || 'ohos' => 'Mozilla/5.0 (Linux; Android 14; Mobile)',
        'macos' => 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)',
        'linux' => 'Mozilla/5.0 (X11; Linux x86_64)',
        _ => 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)',
      };

  /// Platform the Connect player (track-playback registration) declares.
  ///
  /// Spotify does not support sound from the web player in mobile browsers,
  /// and a player registered as a mobile web player (`smartphone` /
  /// `…;mobile`) does not show up in other devices' device lists. So on
  /// Android the player always registers as a desktop web player (UA,
  /// client-token and the registration request all agree); other platforms
  /// use the local platform as before.
  static String get connectReceiverOs => connectReceiverOsFor(_currentOs);

  static String connectReceiverOsFor(String operatingSystem) =>
      switch (operatingSystem) {
        'macos' || 'linux' || 'windows' => operatingSystem,
        _ => 'windows',
      };

  /// Platform field in the web player's `client-token` request, consistent
  /// with the current OS and UA.
  static ({String os, String osVersion, String deviceType}) get jsSdkPlatform =>
      jsSdkPlatformFor(_currentOs);

  static ({String os, String osVersion, String deviceType}) jsSdkPlatformFor(
    String operatingSystem,
  ) => switch (operatingSystem) {
    'android' ||
    'ohos' => (os: 'android', osVersion: '14', deviceType: 'smartphone'),
    'macos' => (os: 'osx', osVersion: '10.15.7', deviceType: 'computer'),
    'linux' => (os: 'linux', osVersion: 'x86_64', deviceType: 'computer'),
    _ => (os: 'windows', osVersion: 'NT 10.0', deviceType: 'computer'),
  };

  /// `platform_identifier` in the `track-playback/v1/devices` registration
  /// request, aligned with the current OS and UA.
  static String get webPlatformIdentifier =>
      webPlatformIdentifierFor(_currentOs);

  static String webPlatformIdentifierFor(String operatingSystem) =>
      switch (operatingSystem) {
        'android' || 'ohos' => 'web_player android 14;chrome 131.0.0.0;mobile',
        'macos' => 'web_player osx 10.15.7;chrome 154.0.0.0;desktop',
        'linux' => 'web_player linux x86_64;chrome 154.0.0.0;desktop',
        _ => 'web_player windows 10;chrome 154.0.0.0;desktop',
      };

  /// Cleans the default Android WebView UA (removes the `; wv` and
  /// `Version/x.y` markers) so it matches real Chromium Client Hints.
  static String cleanAndroidWebViewUserAgent(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return androidWebUserAgent;
    final cleaned = trimmed
        .replaceAll(RegExp(r';\s*wv\b|\bwv;\s*'), '')
        .replaceAll(RegExp(r'\bVersion/\d+(?:\.\d+)*\s+'), '')
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .trim();
    return cleaned.isEmpty ? androidWebUserAgent : cleaned;
  }

  /// Login page UA on HarmonyOS. ArkWeb's own UA names the device type and
  /// `OpenHarmony` instead of an OS that sign-in pages know, so this keeps the
  /// Android UA used everywhere else on HarmonyOS, with the Chrome version
  /// ArkWeb is really built on.
  static String ohosWebViewUserAgent(String? raw) {
    final major = chromeMajorVersion(raw);
    if (major == null) return androidWebUserAgent;
    return androidWebUserAgent.replaceFirst(
      RegExp(r'Chrome/\d+\.'),
      'Chrome/$major.',
    );
  }

  /// Chrome major version of a WebView user agent; null when there is none.
  static int? chromeMajorVersion(String? userAgent) {
    final match = RegExp(r'\bChrome/(\d+)\.').firstMatch(userAgent ?? '');
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  /// Oldest Android System WebView (Chrome major version) that third-party
  /// login pages such as Apple's are expected to render on; older versions
  /// get a hint on the login page to update it.
  static const int minLoginWebViewMajor = 100;

  /// Spotify's own "create or reset a password" page (linked from its
  /// "Logging in to Spotify with Apple" help article). Opened in the system
  /// browser when the WebView is too old for Apple / Google sign-in, so the
  /// account gets a password for the email + password login.
  static const String passwordResetUrl = 'https://spotify.com/password-reset';

  static const String clientTokenEndpoint =
      'https://clienttoken.spotify.com/v1/clienttoken';

  /// Generates a 40-hex-digit device ID (Spotify device_id format).
  static String generateDeviceId() {
    final rnd = Random.secure();
    final sb = StringBuffer();
    for (var i = 0; i < 40; i++) {
      sb.write(rnd.nextInt(16).toRadixString(16));
    }
    return sb.toString();
  }
}
