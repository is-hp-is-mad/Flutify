import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../core/platform/flutify_platform.dart';

/// Whether the user navigates with a screen reader.
///
/// On Android this is touch exploration (see ScreenReaderPlugin.kt).
/// [MediaQueryData.accessibleNavigation] is too broad there: Flutter turns it
/// on as soon as any accessibility service (password manager, auto-clicker...)
/// reads the screen once, and leaves it on. Other platforms use that flag.
class ScreenReader {
  ScreenReader._();

  static const MethodChannel _channel = MethodChannel('flutify/screen_reader');

  static final ValueNotifier<bool> _touchExploration = ValueNotifier(false);
  static bool _started = false;

  /// Notifies when [isActive] may have changed on Android.
  static Listenable get changes {
    _start();
    return _touchExploration;
  }

  static bool get _usesNativeChannel =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          FlutifyPlatform.isOhos);

  static bool isActive(BuildContext context) {
    if (!_usesNativeChannel) {
      return MediaQuery.accessibleNavigationOf(context);
    }
    _start();
    return _touchExploration.value;
  }

  static void _start() {
    if (_started || !_usesNativeChannel) {
      return;
    }
    _started = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'touchExplorationChanged') {
        _touchExploration.value = call.arguments == true;
      }
    });
    unawaited(_read());
  }

  static Future<void> _read() async {
    try {
      _touchExploration.value =
          await _channel.invokeMethod<bool>('isTouchExplorationEnabled') ??
          false;
    } on PlatformException catch (e) {
      debugPrint('[screen_reader] 读取读屏状态失败：$e');
    } on MissingPluginException {
      // Headless widget tests: no screen reader.
    }
  }

  /// Forgets the state, so the next use asks the platform again.
  @visibleForTesting
  static void debugReset() {
    _started = false;
    _touchExploration.value = false;
  }
}
