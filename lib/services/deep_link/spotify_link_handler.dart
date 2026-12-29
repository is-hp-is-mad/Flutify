import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/platform/flutify_platform.dart';

/// `spotify:` / `open.spotify.com` links opened from the system (Windows,
/// Android, macOS, Linux).
///
/// The native side handles registration and forwarding:
/// - Windows: windows/runner/protocol_handler.cpp (HKCU registration +
///   single-instance WM_COPYDATA forwarding);
/// - Android: SpotifyLinkPlugin.kt (intent-filter + singleTask onNewIntent);
/// - macOS: Info.plist CFBundleURLTypes + AppDelegate's kAEGetURL (the system
///   itself is single-instance);
/// - iOS: PlatformFeatures.swift (only what is chosen on the app icon's menu,
///   widgets and Shortcuts; `spotify:` stays with the Spotify app);
/// - Linux: x-scheme-handler/spotify in the .desktop file + open forwarding
///   from the single-instance GApplication.
/// A link in the launch arguments is fetched once via `initialLink`; links
/// forwarded from other instances at runtime are pushed via `openLink`.
class SpotifyLinkHandler {
  SpotifyLinkHandler._();

  static const MethodChannel _channel = MethodChannel('flutify/protocol');

  static bool get isSupported =>
      !kIsWeb &&
      (Platform.isWindows ||
          Platform.isAndroid ||
          Platform.isMacOS ||
          Platform.isIOS ||
          Platform.isLinux ||
          FlutifyPlatform.isOhos);

  /// Whether "set as default" is possible in the app: Windows only; on
  /// Android it's decided by the system's app chooser.
  static bool get canSetDefault => !kIsWeb && Platform.isWindows;

  static void Function(String link)? _onLink;

  /// Links that arrived with no main screen to receive them (e.g. not logged
  /// in), delivered on the next [attach].
  static String? _pending;

  static void _deliver(String link) {
    final onLink = _onLink;
    if (onLink == null) {
      _pending = link;
    } else {
      onLink(link);
    }
  }

  /// Call once the main screen is ready: later links go to [onLink]; a link
  /// from the launch arguments is delivered once right away.
  /// Call again when the main screen is rebuilt (e.g. after logging in again)
  /// to replace the callback.
  static Future<void> attach(void Function(String link) onLink) async {
    if (!isSupported) return;
    _onLink = onLink;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'openLink' && call.arguments is String) {
        _deliver(call.arguments as String);
      }
    });
    try {
      final initial = await _channel.invokeMethod<String>('initialLink');
      if (initial != null && initial.isNotEmpty) _deliver(initial);
    } on PlatformException catch (_) {
    } on MissingPluginException catch (_) {}
    final pending = _pending;
    _pending = null;
    if (pending != null) _deliver(pending);
  }

  /// Call when the main screen is disposed; only clears the callback if it's
  /// still ours, so a new screen's callback isn't removed by mistake.
  static void detach(void Function(String link) onLink) {
    if (_onLink == onLink) _onLink = null;
  }

  /// Which program the system currently uses to open `spotify:` links.
  static Future<SpotifyLinkStatus?> status() async {
    if (!canSetDefault) return null;
    try {
      final map = await _channel.invokeMapMethod<String, Object?>('status');
      if (map == null) return null;
      return SpotifyLinkStatus(
        isDefault: map['isDefault'] == true,
        otherHandler: (map['otherHandler'] as String?) ?? '',
      );
    } on PlatformException catch (_) {
      return null;
    } on MissingPluginException catch (_) {
      return null;
    }
  }

  /// Sets as default (backing up the original handler) or restores the
  /// original handler.
  static Future<SpotifyLinkSetResult> setDefault(bool enable) async {
    if (!canSetDefault) return SpotifyLinkSetResult.failed;
    try {
      final result = await _channel.invokeMethod<String>('setDefault', enable);
      return switch (result) {
        'ok' => SpotifyLinkSetResult.ok,
        'userChoice' => SpotifyLinkSetResult.needsSystemSettings,
        _ => SpotifyLinkSetResult.failed,
      };
    } on PlatformException catch (_) {
      return SpotifyLinkSetResult.failed;
    } on MissingPluginException catch (_) {
      return SpotifyLinkSetResult.failed;
    }
  }
}

@immutable
class SpotifyLinkStatus {
  final bool isDefault;

  /// When it isn't Flutify, the current handler's executable name (e.g.
  /// `Spotify.exe`); empty if there is none.
  final String otherHandler;

  const SpotifyLinkStatus({
    required this.isDefault,
    required this.otherHandler,
  });
}

enum SpotifyLinkSetResult {
  ok,

  /// The user picked another program for spotify: in Windows "Default apps":
  /// it can only be changed in system settings.
  needsSystemSettings,
  failed,
}
