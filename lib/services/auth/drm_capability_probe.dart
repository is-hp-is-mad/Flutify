import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../core/platform/flutify_platform.dart';
import '../eme/chrome/linux_chrome.dart';
import '../eme/chrome/linux_firefox.dart';
import '../eme/webview_runtime.dart';

/// Probes whether the current device can decrypt Spotify tracks via WebView /
/// system Widevine or FairPlay DRM.
///
/// Platforms where WebView/DRM playback works prefer Web API sign-in; platforms
/// where it cannot (HarmonyOS, Android devices without Widevine, Linux without
/// Chrome/Chromium/Firefox, Windows without a usable WebView2 runtime) prefer
/// Desktop API sign-in instead.
class DrmCapabilityProbe {
  DrmCapabilityProbe._();

  static const MethodChannel _androidDrmChannel = MethodChannel(
    'com.flutify/native_drm',
  );

  static Future<bool>? _cachedPreferDesktop;

  /// Synchronous best-effort hint before the async probe completes.
  static bool get initialPreferDesktop =>
      !FlutifyPlatform.isTest && FlutifyPlatform.isOhos;

  /// Returns true when the login screen should prioritize Desktop API over
  /// Web API because WebView / system DRM decryption is unavailable.
  static Future<bool> preferDesktopLogin() {
    if (FlutifyPlatform.isTest || kIsWeb) return Future.value(false);
    if (FlutifyPlatform.isOhos) return Future.value(true);
    return _cachedPreferDesktop ??= _probe();
  }

  @visibleForTesting
  static void resetCache() => _cachedPreferDesktop = null;

  static Future<bool> _probe() async {
    try {
      if (Platform.isAndroid) {
        final supported = await _androidDrmChannel
            .invokeMethod<bool>('isWidevineSupported')
            .timeout(const Duration(milliseconds: 1500));
        return supported == false;
      }
      if (Platform.isLinux) {
        return LinuxChrome.findExecutable() == null &&
            LinuxFirefox.findExecutable() == null;
      }
      if (Platform.isWindows) {
        final version = await WebViewEnvironment.getAvailableVersion().timeout(
          const Duration(milliseconds: 1500),
        );
        return version == null ||
            version.isEmpty ||
            WebViewRuntime.isOutdated(version, DateTime.now());
      }
    } catch (_) {
      // On probe error, fall back to the platform's default preference.
    }
    return false;
  }
}
