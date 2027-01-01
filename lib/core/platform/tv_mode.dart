import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'flutify_platform.dart';

/// Whether the app is used from a distance with a remote control, that is, on
/// an Android TV or TV box. See `TvRemote` for what it changes.
abstract final class TvMode {
  static const MethodChannel _channel = MethodChannel('flutify/tv');

  static final ValueNotifier<bool> _active = ValueNotifier(false);

  /// Notifies when the mode changes: a box that doesn't say it is a TV turns
  /// out to be one at the first press of a remote control's OK key.
  static ValueListenable<bool> get active => _active;
  static bool get isActive => _active.value;

  static bool _asked = false;

  /// Only Android phones, tablets, TVs and boxes can turn into a TV.
  static bool get possible =>
      _testPossible ??
      (!kIsWeb && !FlutifyPlatform.isOhos && Platform.isAndroid);
  static bool? _testPossible;

  /// Asks the system. Without a reply (the media service started the app in
  /// the background, so there is no activity yet) the next call asks again.
  static Future<void> initialize() async {
    if (!possible || _asked || isActive) return;
    try {
      final tv = await _channel
          .invokeMethod<bool>('isTv')
          .timeout(const Duration(seconds: 2));
      _asked = true;
      if (tv ?? false) activate();
    } catch (e) {
      debugPrint('[TV] 没问到是不是电视: $e');
    }
  }

  static void activate() => _active.value = true;

  /// Whether the pointer moved with the remote control is on a web page, which
  /// would otherwise keep the arrow keys for itself.
  static void setPointerOnPage(bool on) {
    if (!possible || _testPossible != null) return;
    unawaited(
      _channel
          .invokeMethod<void>('pointerOnPage', on)
          .catchError((Object _) {}),
    );
  }

  @visibleForTesting
  static void debugSet({required bool active}) {
    _testPossible = active ? true : null;
    _active.value = active;
  }
}
