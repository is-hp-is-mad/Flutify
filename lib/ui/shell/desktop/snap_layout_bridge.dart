import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../core/render/ui_scale.dart';
import 'desktop_window.dart';

/// Dart side of Windows 11 snap layouts (the snap picker that pops up when the
/// mouse rests on the maximize button).
///
/// Native implementation in `windows/runner/snap_layout.cpp`: the system only
/// recognizes areas where the top-level window returns HTMAXBUTTON, so the
/// custom maximize button has to tell the native side where it is. Mouse
/// messages in that area then go to the system and never reach Flutter, so the
/// native side reports hover / pressed state and clicks back through [hovered]
/// / [pressed] / the click callback.
class SnapLayoutBridge {
  SnapLayoutBridge._();

  static const MethodChannel _channel = MethodChannel('flutify/window');

  /// Hover / pressed state reported by the native side (Flutter receives no
  /// pointer events while the mouse is over the maximize button).
  static final ValueNotifier<bool> hovered = ValueNotifier(false);
  static final ValueNotifier<bool> pressed = ValueNotifier(false);

  static bool _initialized = false;
  static Rect? _sent;
  static Rect? _pending;
  static bool _flushScheduled = false;

  /// Only active in real Windows windows (does nothing in tests or on other
  /// platforms).
  static bool get supported =>
      !kIsWeb && Platform.isWindows && DesktopWindow.enabled;

  static void _ensureInitialized() {
    if (_initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'maximizeButtonState':
          final args = call.arguments as Map?;
          hovered.value = args?['hovered'] == true;
          pressed.value = args?['pressed'] == true;
        case 'maximizeButtonClick':
          await DesktopWindow.toggleMaximize();
      }
    });
  }

  /// Updates the maximize button's position (the window's own logical pixels,
  /// see [UiScale.rectToWindow], relative to the Flutter view); null means the button isn't on screen. Multiple updates
  /// within one frame send only the last one, after the frame.
  static void report(Rect? rect) {
    if (!supported) return;
    _ensureInitialized();
    _pending = rect;
    if (_flushScheduled) return;
    _flushScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _flushScheduled = false;
      final rect = _pending;
      if (rect == _sent) return;
      _sent = rect;
      if (rect == null) {
        hovered.value = false;
        pressed.value = false;
      }
      _channel
          .invokeMethod<void>(
            'setMaximizeButton',
            rect == null
                ? null
                : {
                    'left': rect.left,
                    'top': rect.top,
                    'width': rect.width,
                    'height': rect.height,
                  },
          )
          .catchError((Object _) {}); // older runners lack this channel
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }
}

/// Wraps the custom maximize button: checks its own position in the window on
/// every paint and tells the native side when it changes; clears it when
/// removed from the UI (e.g. entering system full screen).
class SnapLayoutAnchor extends SingleChildRenderObjectWidget {
  const SnapLayoutAnchor({super.key, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSnapLayoutAnchor();
}

class _RenderSnapLayoutAnchor extends RenderProxyBox {
  Rect? _last;

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    if (!SnapLayoutBridge.supported) return;
    final rect = UiScale.rectToWindow(localToGlobal(Offset.zero) & size);
    if (rect != _last) {
      _last = rect;
      SnapLayoutBridge.report(rect);
    }
  }

  @override
  void detach() {
    if (_last != null) {
      _last = null;
      SnapLayoutBridge.report(null);
    }
    super.detach();
  }
}
