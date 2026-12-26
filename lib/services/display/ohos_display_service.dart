import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/platform/flutify_platform.dart';

/// Physical hinge posture reported by HarmonyOS `display.getFoldStatus()`.
enum OhosFoldStatus { unknown, expanded, folded, halfFolded }

/// Active logical display mode reported by HarmonyOS
/// `display.getFoldDisplayMode()`.
enum OhosFoldDisplayMode { unknown, full, main, sub, coordination }

/// Snapshot of the current HarmonyOS foldable / outer-screen state.
@immutable
class OhosDisplayState {
  final bool isFoldable;
  final OhosFoldStatus foldStatus;
  final OhosFoldDisplayMode displayMode;
  final int widthPx;
  final int heightPx;
  final double densityPixels;

  const OhosDisplayState({
    this.isFoldable = false,
    this.foldStatus = OhosFoldStatus.unknown,
    this.displayMode = OhosFoldDisplayMode.unknown,
    this.widthPx = 0,
    this.heightPx = 0,
    this.densityPixels = 1.0,
  });

  static const OhosDisplayState initial = OhosDisplayState();

  /// Whether HarmonyOS explicitly reports the sub / outer cover display mode
  /// (e.g. Huawei Pocket 2, Pocket S, Pura X folded cover screen).
  bool get isSubDisplay => displayMode == OhosFoldDisplayMode.sub;

  /// Parses the map sent by `OhosDisplayPlugin.ets`.
  factory OhosDisplayState.fromMap(Map<Object?, Object?> map) {
    int readInt(String key) {
      final v = map[key];
      return v is int ? v : (v is num ? v.toInt() : 0);
    }

    double readDouble(String key, double fallback) {
      final v = map[key];
      return v is num && v > 0 ? v.toDouble() : fallback;
    }

    return OhosDisplayState(
      isFoldable: map['isFoldable'] == true,
      foldStatus: switch (map['foldStatus']) {
        'expanded' => OhosFoldStatus.expanded,
        'folded' => OhosFoldStatus.folded,
        'halfFolded' => OhosFoldStatus.halfFolded,
        _ => OhosFoldStatus.unknown,
      },
      displayMode: switch (map['displayMode']) {
        'full' => OhosFoldDisplayMode.full,
        'main' => OhosFoldDisplayMode.main,
        'sub' => OhosFoldDisplayMode.sub,
        'coordination' => OhosFoldDisplayMode.coordination,
        _ => OhosFoldDisplayMode.unknown,
      },
      widthPx: readInt('width'),
      heightPx: readInt('height'),
      densityPixels: readDouble('densityPixels', 1.0),
    );
  }

  /// Whether the window should use the compact outer/cover screen layout on
  /// HarmonyOS.
  ///
  /// Matches both:
  /// 1. Explicit `FOLD_DISPLAY_MODE_SUB` (flip/pocket cover screens), and
  /// 2. Compact square/small outer-screen window geometry (such as Pura X's
  ///    3.5-inch 1:1 cover screen or Pocket 2's cover screen, where both sides
  ///    are under 540 logical px and shortestSide <= 420 logical px).
  bool isOuterScreenForSize(Size logicalSize) {
    if (isSubDisplay) return true;
    final shortest = math.min(logicalSize.width, logicalSize.height);
    final longest = math.max(logicalSize.width, logicalSize.height);
    if (shortest <= 0 || longest <= 0) return false;
    if (foldStatus == OhosFoldStatus.folded &&
        shortest <= 440 &&
        longest <= 560) {
      return true;
    }
    return shortest <= 420 && longest <= 540;
  }

  @override
  bool operator ==(Object other) =>
      other is OhosDisplayState &&
      other.isFoldable == isFoldable &&
      other.foldStatus == foldStatus &&
      other.displayMode == displayMode &&
      other.widthPx == widthPx &&
      other.heightPx == heightPx &&
      other.densityPixels == densityPixels;

  @override
  int get hashCode => Object.hash(
    isFoldable,
    foldStatus,
    displayMode,
    widthPx,
    heightPx,
    densityPixels,
  );
}

/// Tracks HarmonyOS foldable posture and outer/cover screen transitions over
/// MethodChannel `flutify/ohos_display`.
class OhosDisplayService extends ChangeNotifier {
  static const MethodChannel _channel = MethodChannel('flutify/ohos_display');

  static final OhosDisplayService instance = OhosDisplayService._();

  OhosDisplayService._();

  OhosDisplayState _state = OhosDisplayState.initial;
  bool _started = false;

  OhosDisplayState get state => _state;

  /// Starts listening to native fold / display mode events (no-op off OHOS).
  void ensureStarted() {
    if (_started || !FlutifyPlatform.isOhos) return;
    _started = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'displayStateChanged' && call.arguments is Map) {
        _update(
          OhosDisplayState.fromMap(call.arguments as Map<Object?, Object?>),
        );
      }
    });
    unawaited(refresh());
  }

  /// Queries the current display state from `OhosDisplayPlugin.ets`.
  Future<void> refresh() async {
    if (!FlutifyPlatform.isOhos) return;
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'getDisplayState',
      );
      if (raw != null) _update(OhosDisplayState.fromMap(raw));
    } on MissingPluginException {
      // Headless tests or runner without OhosDisplayPlugin.
    } on PlatformException {
      // Ignore transient display query errors.
    }
  }

  void _update(OhosDisplayState next) {
    if (next == _state) return;
    _state = next;
    notifyListeners();
  }

  @visibleForTesting
  void debugSetState(OhosDisplayState state) => _update(state);

  @visibleForTesting
  void debugReset() {
    _started = false;
    _state = OhosDisplayState.initial;
  }
}
