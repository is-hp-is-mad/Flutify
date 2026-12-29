import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// macOS: the small player in the menu bar.
///
/// It shows what the native media controls already know, so Dart only turns it
/// on and off and passes the button names (read out by VoiceOver and shown as
/// tooltips). Native side: `macos/Runner/MenuBarPlayer.swift`.
class MenuBarPlayer {
  static const MethodChannel _channel = MethodChannel(
    'flutify/menu_bar_player',
  );

  Map<String, Object>? _applied;

  static bool get supported => !kIsWeb && Platform.isMacOS;

  Future<void> configure({
    required bool enabled,
    required String play,
    required String pause,
    required String next,
    required String previous,
    required String open,
    required String idle,
  }) async {
    final arguments = {
      'enabled': enabled,
      'play': play,
      'pause': pause,
      'next': next,
      'previous': previous,
      'open': open,
      'idle': idle,
    };
    if (mapEquals(arguments, _applied)) return;
    _applied = arguments;
    try {
      await _channel.invokeMethod<void>('configure', arguments);
    } on MissingPluginException {
      // Tests, older runner
    } on PlatformException catch (e) {
      debugPrint('[menu-bar] 设置失败：${e.message}');
    }
  }
}
