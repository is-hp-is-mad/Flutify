import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Tracks the extra UI scale factor reported by the Linux GTK3 runner when the
/// desktop environment uses fractional DPI scaling (`gtk-xft-dpi` /
/// `GDK_DPI_SCALE`) beyond GTK3's integer `scale-factor`.
///
/// On non-Linux platforms (and in tests without the native runner), [scale]
/// stays `1.0`.
class LinuxScaleService {
  LinuxScaleService._();

  static const MethodChannel _channel = MethodChannel('flutify/linux_scale');

  static final ValueNotifier<double> scale = ValueNotifier<double>(1.0);
  static bool _initialized = false;

  static void ensureInitialized() {
    if (_initialized || kIsWeb || !Platform.isLinux) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'scaleChanged') {
        _apply(call.arguments);
      }
    });
    unawaited(
      _channel
          .invokeMethod<num>('getUiScale')
          .then(_apply)
          .catchError((Object _) {}),
    );
  }

  static void _apply(Object? raw) {
    if (raw is! num) return;
    final value = raw.toDouble();
    if (!value.isFinite) return;
    final clamped = value < 1.02 ? 1.0 : value.clamp(1.0, 3.0);
    if ((clamped - scale.value).abs() >= 0.005) {
      scale.value = clamped;
    }
  }
}
