import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/platform/flutify_platform.dart';
import '../../core/render/ui_scale.dart';

/// One line of a native menu. A line with an empty [label] is a divider.
@immutable
class ImmersiveMenuLine {
  const ImmersiveMenuLine({
    this.id = -1,
    this.label = '',
    this.subtitle = '',
    this.icon = '',
    this.checked = false,
    this.destructive = false,
    this.enabled = true,
    this.submenu = false,
    this.heading = false,
  });

  final int id;
  final String label;
  final String subtitle;

  /// A `data:image/png;base64,` address, or empty.
  final String icon;
  final bool checked;
  final bool destructive;
  final bool enabled;
  final bool submenu;
  final bool heading;

  Map<String, Object> toMap() => {
    'id': id,
    'label': label,
    'subtitle': subtitle,
    'icon': icon,
    'checked': checked,
    'destructive': destructive,
    'enabled': enabled,
    'submenu': submenu,
    'heading': heading,
  };
}

/// The bottom bar for the native side; positions in logical pixels from the top
/// left corner of the window. The system knows nothing about [UiScale], so
/// what is sent to it is in the window's own.
@immutable
class ImmersiveBarConfig {
  const ImmersiveBarConfig({
    required this.rect,
    required this.labels,
    required this.index,
    required this.accent,
    required this.foreground,
  });

  final Rect rect;
  final List<String> labels;
  final int index;
  final Color accent;
  final Color foreground;

  static String _argb(Color c) =>
      '#${c.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()}';

  Map<String, Object> toMap() => {
    ..._place(rect),
    'labels': labels,
    'index': index,
    'accent': _argb(accent),
    'foreground': _argb(foreground),
  };

  @override
  bool operator ==(Object other) =>
      other is ImmersiveBarConfig && mapEquals(_key, other._key);

  @override
  int get hashCode => Object.hashAll(_key.values);

  Map<String, Object> get _key => {...toMap(), 'labels': labels.join('\n')};
}

Map<String, Object> _place(Rect rect) {
  final place = UiScale.rectToWindow(rect);
  return {
    'x': place.left,
    'y': place.top,
    'width': place.width,
    'height': place.height,
  };
}

/// HarmonyOS's own components with the immersive light material
/// (`沉浸光感`), drawn by the system over the Flutter page (see
/// ImmersiveGlassPlugin.ets).
///
/// The material needs HarmonyOS 7.0 (API 26) and a device that supports it.
/// Everywhere else [initialize] leaves [FlutifyPlatform.supportsImmersiveGlass]
/// false, and the theme looks like MD3E.
class ImmersiveGlass {
  ImmersiveGlass._();

  static final ImmersiveGlass instance = ImmersiveGlass._();

  static const MethodChannel _channel = MethodChannel(
    'com.flutify/immersive_glass',
  );

  /// Whether the native bar is on screen. Flutter keeps drawing its own until
  /// then, so there is never a page without a bar.
  final ValueNotifier<bool> barShown = ValueNotifier(false);

  /// The tab tapped in the native bar.
  ValueChanged<int>? onTab;

  ImmersiveBarConfig? _bar;
  String _colorMode = 'system';

  /// Asks the system once at startup, before the first theme is built.
  Future<void> initialize() async {
    if (!FlutifyPlatform.isOhos) return;
    _channel.setMethodCallHandler(_onCall);
    try {
      FlutifyPlatform.supportsImmersiveGlass =
          await _channel
              .invokeMethod<bool>('isSupported')
              .timeout(const Duration(seconds: 2)) ??
          false;
    } on Object catch (e) {
      debugPrint('[immersive] 查询沉浸光感失败，使用 MD3E：$e');
    }
  }

  Future<void> _onCall(MethodCall call) async {
    switch (call.method) {
      case 'tab':
        onTab?.call(call.arguments as int);
      case 'barShown':
        // A late answer from a bar that has been taken away since.
        barShown.value = _bar != null && call.arguments == true;
    }
  }

  void showBar(ImmersiveBarConfig config) {
    if (config == _bar) return;
    _bar = config;
    unawaited(_send('showBar', config.toMap()));
  }

  void hideBar() {
    if (_bar == null) return;
    _bar = null;
    barShown.value = false;
    unawaited(_send('hideBar'));
  }

  /// `light`, `dark` or `system`: the system draws the material and its menus
  /// in the app's color mode.
  void setColorMode(String mode) {
    if (mode == _colorMode) return;
    _colorMode = mode;
    unawaited(_send('colorMode', mode));
  }

  /// False once the system has failed to show a menu. The rest of the session
  /// then uses Flutter's at once, instead of waiting for the system each time.
  bool get menusWork => _menusWork;
  bool _menusWork = true;

  /// The id of the chosen line, -1 when the menu was dismissed, null when it
  /// could not be shown.
  Future<int?> showMenu(Rect anchor, List<ImmersiveMenuLine> lines) async {
    final id = await _send<int>('showMenu', {
      ..._place(anchor),
      'items': [for (final line in lines) line.toMap()],
    });
    if (id == null) {
      debugPrint('[immersive] 系统菜单没有显示，改用 Flutter 的菜单');
      _menusWork = false;
    }
    return id;
  }

  /// Null when the dialog could not be shown.
  Future<bool?> confirm({
    required String title,
    required String message,
    required String cancel,
    required String confirm,
    bool destructive = false,
  }) => _send<bool>('confirm', {
    'title': title,
    'message': message,
    'cancel': cancel,
    'confirm': confirm,
    'destructive': destructive,
  });

  /// False when the toast could not be shown. [bottom] is the distance from
  /// the bottom of the window.
  Future<bool> toast(
    String message, {
    required Duration duration,
    required double bottom,
  }) async =>
      await _send<bool>('toast', {
        'message': message,
        // The system's own limits.
        'duration': duration.inMilliseconds.clamp(1500, 10000),
        'bottom': UiScale.toWindow(bottom),
      }) ??
      false;

  Future<T?> _send<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException catch (e) {
      debugPrint('[immersive] $method 失败：$e');
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @visibleForTesting
  void debugReset() {
    _bar = null;
    _colorMode = 'system';
    barShown.value = false;
    onTab = null;
    _menusWork = true;
    FlutifyPlatform.supportsImmersiveGlass = false;
  }
}
