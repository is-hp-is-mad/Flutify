import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../platform/flutify_platform.dart';
import '../platform/tv_mode.dart';

/// Size of the whole interface: text, icons, covers and spacing together
/// (settings "Interface size").
///
/// It works like a different pixel density of the window. [UiScaleBinding]
/// lays the app out in fewer (or more) logical pixels and draws each of them
/// larger (or smaller), so text stays sharp, and positions, gestures, menus
/// and dragging all keep working in one coordinate system. [UiScaleMedia]
/// gives the widgets the matching [MediaQuery].
///
/// Only what leaves Flutter needs care: positions handed to native code are in
/// the window's own logical pixels, see [toWindow] and [fromWindow].
abstract final class UiScale {
  /// Range and step of the setting.
  static const double min = 0.7;
  static const double max = 2.5;
  static const double step = 0.05;

  /// The setting's value for "choose by itself".
  static const double auto = 0;

  /// The interface never gets larger than leaves this many logical pixels in
  /// the window: narrower or lower, pages stop fitting, and the setting itself
  /// could get out of reach.
  static const Size smallestLayout = Size(320, 400);

  /// Displays whose shorter side is at least this many logical pixels, on a
  /// system made for touch, have a pixel density set too low for their size
  /// (car head units with a 2.5K screen at density 1). Tablets stay below.
  static const double _sparseDisplay = 1200;
  static const double _comfortableSide = 900;
  static const double _maxAutomatic = 2;

  static final ValueNotifier<double> _factor = ValueNotifier(1);
  static double _preference = auto;
  static double _system = 1;
  static double _base = 1;
  static double _limit = double.infinity;
  static double _automatic = 1;

  /// What the interface is really scaled by at the moment, on top of the
  /// window's own pixel density.
  static ValueListenable<double> get factor => _factor;
  static double get value => _factor.value;

  /// The user's choice; [auto] follows the system and the display.
  static set preference(double value) {
    if (value == _preference) return;
    _preference = value;
    _update();
  }

  /// Scaling the desktop environment asks for and Flutter doesn't apply by
  /// itself (Linux). The user's choice comes on top of it.
  static set system(double value) {
    if (value == _system) return;
    _system = value;
    _update();
  }

  /// The choice made for [auto] on this display, in the terms of the setting.
  static double get automatic => _automatic;

  /// The largest setting that still has an effect in this window.
  static double get largestUseful {
    final fits = _limit / (_system * _base);
    if (fits >= max) return max;
    return math.max(1, (fits / step + 1e-6).floor() * step);
  }

  /// A length or position on screen, from the app's logical pixels to the
  /// window's own, which native code works in.
  static double toWindow(double length) => length * value;
  static Rect rectToWindow(Rect rect) => _scaleRect(rect, value);

  /// The opposite: what a length given by the system is in the app's layout.
  static double fromWindow(double length) => length / value;

  /// [auto] for a display of [size] logical pixels.
  @visibleForTesting
  static double automaticFor(Size size, {required bool touchSystem}) {
    if (!touchSystem || size.shortestSide < _sparseDisplay) return 1;
    final wanted = size.shortestSide / _comfortableSide;
    return ((wanted / step).round() * step).clamp(1, _maxAutomatic);
  }

  /// The largest scale for a window of [size] logical pixels. Never below 1:
  /// a small window is not a reason to shrink anything.
  @visibleForTesting
  static double limitFor(Size size) {
    return math.max(
      1,
      math.min(
        size.width / smallestLayout.width,
        size.height / smallestLayout.height,
      ),
    );
  }

  /// The interface of a TV is made for this size. TVs say they have it, but
  /// boxes come with any pixel density, and things would be tiny or huge.
  static const Size _tvLayout = Size(960, 540);

  /// As far as its pages still fit.
  static const Size _smallestTvLayout = Size(770, 432);

  /// Looks at the display again, after it turned out to be a TV.
  static void refresh() => _update();

  /// What makes a TV of [size] logical pixels have the intended size. The
  /// setting comes on top of it.
  @visibleForTesting
  static double tvBaseFor(Size size) =>
      math.min(size.width / _tvLayout.width, size.height / _tvLayout.height);

  /// Without the binding nothing scales what is drawn, so the factor stays 1
  /// (most widget tests, the lyrics on another display).
  static void _update() {
    final binding = UiScaleBinding._instance;
    if (binding == null || !_measure(binding)) return;
    for (final view in binding.renderViews) {
      view.configuration = binding.createViewConfigurationFor(view);
    }
  }

  /// Returns whether the factor has changed.
  static bool _measure(UiScaleBinding binding) {
    final dispatcher = binding.platformDispatcher;
    final view = dispatcher.implicitView ?? dispatcher.views.firstOrNull;
    if (view == null || view.devicePixelRatio <= 0) return false;
    final window = view.physicalSize / view.devicePixelRatio;
    // Started in the background: there is no window yet
    if (window.isEmpty) return false;
    if (TvMode.isActive) {
      _base = tvBaseFor(window);
      _limit = math.min(
        window.width / _smallestTvLayout.width,
        window.height / _smallestTvLayout.height,
      );
      _automatic = 1;
    } else {
      _base = 1;
      _limit = limitFor(window);
      _automatic = automaticFor(
        _displayOf(view) ?? window,
        touchSystem:
            defaultTargetPlatform == TargetPlatform.android ||
            FlutifyPlatform.isOhos,
      );
    }
    final chosen = _preference == auto ? _automatic : _preference;
    final next = math.min(chosen * _system * _base, _limit);
    if (next == _factor.value) return false;
    _factor.value = next;
    return true;
  }

  /// The display and not the window: a split screen keeps the same scale.
  /// Null where the engine doesn't report it.
  static Size? _displayOf(ui.FlutterView view) {
    try {
      final display = view.display;
      if (display.size.isEmpty || display.devicePixelRatio <= 0) return null;
      return display.size / display.devicePixelRatio;
    } on Object {
      return null;
    }
  }

  static Rect _scaleRect(Rect r, double by) =>
      Rect.fromLTRB(r.left * by, r.top * by, r.right * by, r.bottom * by);

  /// [data] of the window as the app's layout sees it.
  static MediaQueryData _media(MediaQueryData data, double factor) {
    if (factor == 1) return data;
    final slop = data.gestureSettings.touchSlop;
    return data.copyWith(
      size: data.size / factor,
      devicePixelRatio: data.devicePixelRatio * factor,
      padding: data.padding / factor,
      viewPadding: data.viewPadding / factor,
      viewInsets: data.viewInsets / factor,
      systemGestureInsets: data.systemGestureInsets / factor,
      gestureSettings: DeviceGestureSettings(
        touchSlop: slop == null ? null : slop / factor,
      ),
      displayFeatures: [
        for (final feature in data.displayFeatures)
          ui.DisplayFeature(
            bounds: _scaleRect(feature.bounds, 1 / factor),
            type: feature.type,
            state: feature.state,
          ),
      ],
    );
  }

  @visibleForTesting
  static void debugReset() {
    _preference = auto;
    _system = 1;
    _update();
  }
}

/// Gives everything below the [MediaQuery] that belongs to [UiScale]. Goes
/// between the window's own and the first widget that looks at it.
class UiScaleMedia extends StatelessWidget {
  final Widget child;

  const UiScaleMedia({super.key, required this.child});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
    valueListenable: UiScale.factor,
    builder: (context, factor, child) => MediaQuery(
      data: UiScale._media(MediaQuery.of(context), factor),
      child: child!,
    ),
    child: child,
  );
}

/// Applies [UiScale] where the engine and the framework meet: the size and
/// density the views are laid out and drawn with, and incoming pointers.
mixin UiScaleBinding on WidgetsBinding {
  static UiScaleBinding? _instance;

  @override
  void initInstances() {
    super.initInstances();
    _instance = this;
    final handle = platformDispatcher.onPointerDataPacket;
    if (handle != null) {
      platformDispatcher.onPointerDataPacket = (packet) => handle(
        UiScale.value == 1
            ? packet
            : ui.PointerDataPacket(
                data: [
                  for (final data in packet.data)
                    _scalePointer(data, 1 / UiScale.value),
                ],
              ),
      );
    }
    UiScale._measure(this);
  }

  @override
  void handleMetricsChanged() {
    UiScale._measure(this);
    super.handleMetricsChanged();
  }

  @override
  ViewConfiguration createViewConfigurationFor(RenderView renderView) {
    final base = super.createViewConfigurationFor(renderView);
    final factor = UiScale.value;
    if (factor == 1) return base;
    final density = base.devicePixelRatio * factor;
    return ViewConfiguration(
      physicalConstraints: base.physicalConstraints,
      logicalConstraints: base.physicalConstraints / density,
      devicePixelRatio: density,
    );
  }

  /// The framework divides these by the window's own density. Only lengths
  /// change; everything else is passed on.
  static ui.PointerData _scalePointer(ui.PointerData d, double by) =>
      ui.PointerData(
        viewId: d.viewId,
        embedderId: d.embedderId,
        timeStamp: d.timeStamp,
        change: d.change,
        kind: d.kind,
        signalKind: d.signalKind,
        device: d.device,
        pointerIdentifier: d.pointerIdentifier,
        physicalX: d.physicalX * by,
        physicalY: d.physicalY * by,
        physicalDeltaX: d.physicalDeltaX * by,
        physicalDeltaY: d.physicalDeltaY * by,
        buttons: d.buttons,
        obscured: d.obscured,
        synthesized: d.synthesized,
        pressure: d.pressure,
        pressureMin: d.pressureMin,
        pressureMax: d.pressureMax,
        distance: d.distance,
        distanceMax: d.distanceMax,
        size: d.size,
        radiusMajor: d.radiusMajor * by,
        radiusMinor: d.radiusMinor * by,
        radiusMin: d.radiusMin * by,
        radiusMax: d.radiusMax * by,
        orientation: d.orientation,
        tilt: d.tilt,
        platformData: d.platformData,
        scrollDeltaX: d.scrollDeltaX * by,
        scrollDeltaY: d.scrollDeltaY * by,
        panX: d.panX * by,
        panY: d.panY * by,
        panDeltaX: d.panDeltaX * by,
        panDeltaY: d.panDeltaY * by,
        scale: d.scale,
        rotation: d.rotation,
        onRespond: ({bool allowPlatformDefault = false}) =>
            d.respond(allowPlatformDefault: allowPlatformDefault),
      );
}

/// Tells the system where text fields are in the window's own logical pixels.
/// It places the input method's candidate list and iOS's own text menu there,
/// and knows nothing about [UiScale].
class UiScaleMessenger implements BinaryMessenger {
  final BinaryMessenger _messenger;

  const UiScaleMessenger(this._messenger);

  static const _codec = JSONMethodCodec();

  @override
  Future<ByteData?>? send(String channel, ByteData? message) =>
      _messenger.send(channel, _convert(channel, message));

  static ByteData? _convert(String channel, ByteData? message) {
    final by = UiScale.value;
    if (by == 1 || message == null) return message;
    if (channel != 'flutter/textinput' && channel != 'flutter/platform') {
      return message;
    }
    final call = _codec.decodeMethodCall(message);
    final arguments = call.arguments;
    if (arguments is! Map) return message;
    switch (call.method) {
      case 'TextInput.setEditableSizeAndTransform':
        final transform = arguments['transform'];
        if (transform is! List || transform.length != 16) return message;
        // Column by column: the first two rows are x and y in the window
        return _encode(call.method, arguments, 'transform', [
          for (final (i, v) in transform.indexed)
            i % 4 < 2 ? (v as num) * by : v,
        ]);
      case 'ContextMenu.showSystemContextMenu':
        final rect = arguments['targetRect'];
        if (rect is! Map) return message;
        return _encode(call.method, arguments, 'targetRect', {
          for (final MapEntry(:key, :value) in rect.entries)
            key: value is num ? value * by : value,
        });
    }
    return message;
  }

  static ByteData _encode(
    String method,
    Map<Object?, Object?> arguments,
    String key,
    Object value,
  ) => _codec.encodeMethodCall(MethodCall(method, {...arguments, key: value}));

  @override
  void setMessageHandler(String channel, MessageHandler? handler) =>
      _messenger.setMessageHandler(channel, handler);

  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    ui.PlatformMessageResponseCallback? callback,
  ) =>
      // ignore: deprecated_member_use
      _messenger.handlePlatformMessage(channel, data, callback);
}
