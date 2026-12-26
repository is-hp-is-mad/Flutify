import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/platform/flutify_platform.dart';

/// Keeps the screen on (Android: window FLAG_KEEP_SCREEN_ON, see
/// ScreenAwakePlugin.kt; HarmonyOS: window.setWindowKeepScreenOn, see
/// ScreenAwakePlugin.ets).
///
/// Counted per holder: during transition animations the old and new lyrics
/// screens briefly coexist, and auto screen-off resumes only when the last one
/// releases. Does nothing on other platforms.
class ScreenAwake {
  ScreenAwake._();

  static const MethodChannel _channel = MethodChannel('flutify/screen_awake');

  static final Set<Object> _holders = {};

  @visibleForTesting
  static bool get isHeld => _holders.isNotEmpty;

  static void acquire(Object holder) {
    if (_holders.add(holder) && _holders.length == 1) _apply(true);
  }

  static void release(Object holder) {
    if (_holders.remove(holder) && _holders.isEmpty) _apply(false);
  }

  static void _apply(bool on) {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            !FlutifyPlatform.isOhos)) {
      return;
    }
    _channel.invokeMethod<void>('setKeepScreenOn', on).catchError((Object e) {
      debugPrint('[screen_awake] 设置常亮失败：$e');
    });
  }
}
