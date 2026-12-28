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

  /// Test override for [isOhos]. Leave null in production.
  @visibleForTesting
  static bool? debugIsOhosOverride;

  /// Whether we are running on HarmonyOS / OpenHarmony (`ohos`).
  ///
  /// Uses `Platform.operatingSystem == 'ohos'` rather than an SDK-specific
  /// getter so the codebase compiles cleanly on both upstream Flutter and the
  /// OpenHarmony Flutter SDK.
  static bool get isOhos =>
      !kIsWeb && (debugIsOhosOverride ?? Platform.operatingSystem == 'ohos');

  /// Uses the Flutter target so widget tests can exercise iOS interactions.
  static bool get isIOS =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// Whether this HarmonyOS device has the system's immersive light material
  /// (HarmonyOS 7.0 / API 26 and a device that supports it). Set once at
  /// startup by `ImmersiveGlass.initialize`.
  static bool supportsImmersiveGlass = false;

  /// Apple sign-in views use WebKit's own browser identity and page APIs.
  static bool get usesWKWebView =>
      !kIsWeb && !isOhos && (Platform.isIOS || Platform.isMacOS);

  /// Whether we are running on a mobile platform (Android, iOS, or HarmonyOS).
  static bool get isMobile =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS || isOhos);

  /// Whether the current platform has a `flutter_inappwebview` implementation
  /// (embedded WebView available).
  ///
  /// Linux desktop has none, so WebView-based login, share embeds, and EME
  /// playback must degrade cleanly there instead of instantiating
  /// `InAppWebView`. HarmonyOS builds get an ArkWeb implementation from
  /// `ohos/pubspec_overrides.yaml`; a build made without it reports the
  /// missing plugin as an error, and the login page keeps its manual entry.
  static bool get supportsInAppWebView =>
      !kIsWeb &&
      (isOhos ||
          Platform.isWindows ||
          Platform.isAndroid ||
          Platform.isIOS ||
          Platform.isMacOS);

  /// Whether DRM full-track playback via Widevine / FairPlay in an embedded
  /// WebView is supported.
  /// Linux desktop lacks this and uses the protocol path (AP audio key +
  /// AES-CTR) instead; HarmonyOS DRM decryption is intentionally omitted.
  /// An embedded WebView alone is not enough: ArkWeb only offers WisePlay and
  /// ClearKey, neither of which Spotify issues licenses for.
  static bool get supportsEmbeddedDrm => supportsInAppWebView && !isOhos;

  /// Whether the native `com.flutify/motion_video` texture player is available.
  static bool get supportsMotionVideo => !kIsWeb;

  /// Whether the native `com.flutify/apple_music_background` texture plugin is
  /// available.
  static bool get supportsNativeAppleMusicBackground => !kIsWeb && !isOhos;

  /// Linux desktop: no embedded WebView, so login uses system browser OAuth
  /// and full-track playback uses the protocol path (AP key + AES-CTR).
  static bool get isLinuxDesktop => !kIsWeb && Platform.isLinux && !isTest;

  /// Platforms where full-track playback uses the protocol path instead of
  /// embedded Widevine (currently Linux only).
  static bool get usesProtocolPlayback => isLinuxDesktop;
}
