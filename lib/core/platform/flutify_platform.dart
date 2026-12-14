import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

/// Platform capability checks: one place for "which features the current
/// platform supports", instead of `Platform.isXxx` scattered everywhere.
///
/// Background: Linux desktop has no `flutter_inappwebview` implementation, so
/// features that rely on an embedded WebView (WebView login, Widevine/FairPlay
/// EME full-track playback, Canvas video covers, share embeds) must degrade
/// gracefully on Linux instead of crashing at runtime.
class FlutifyPlatform {
  FlutifyPlatform._();

  /// Whether we are running in a widget / unit test (`flutter test` sets
  /// `FLUTTER_TEST`).
  /// Tests must not trigger real native capabilities; the login page and
  /// similar still use implementations that can be pumped.
  static bool get isTest =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  /// Whether the current platform has a `flutter_inappwebview` implementation
  /// (embedded WebView available).
  static bool get supportsInAppWebView =>
      !kIsWeb &&
      (Platform.isWindows ||
          Platform.isAndroid ||
          Platform.isIOS ||
          Platform.isMacOS);

  /// Whether DRM full-track playback via Widevine / FairPlay in an embedded
  /// WebView is supported.
  /// Linux desktop lacks this and uses the protocol path (AP audio key +
  /// AES-CTR) instead.
  static bool get supportsEmbeddedDrm => supportsInAppWebView;

  /// Linux desktop: no embedded WebView, so login uses system browser OAuth
  /// and full-track playback uses the protocol path (AP key + AES-CTR).
  static bool get isLinuxDesktop => !kIsWeb && Platform.isLinux && !isTest;

  /// Platforms where full-track playback uses the protocol path instead of
  /// embedded Widevine (currently Linux only).
  static bool get usesProtocolPlayback => isLinuxDesktop;
}
