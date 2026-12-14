import 'package:flutter/widgets.dart';

import 'perf_flags.dart';

/// Animations / effects that can be temporarily disabled under "Animation
/// debugging" in settings.
///
/// Only for tracking down dropped frames: turn them off one at a time and see
/// whether things get smoother to learn which kind of cost is responsible.
enum DebugToggle {
  /// All transition animations (same as the system "remove animations",
  /// merged into the global disableAnimations).
  allMotion,

  /// Focus transitions on lyric lines (scale / blur / opacity tweens).
  lyricsLineMotion,

  /// Scroll and whole-column shift animations on line changes.
  lyricsScroll,

  /// Full offscreen mask used to fade the top and bottom edges of the lyrics
  /// area.
  lyricsMask,

  /// The BackdropFilter of every LiquidGlass (copies and blurs what is below
  /// on every frame).
  glassBackdrop,

  /// Flowing background (native texture on Android / Flutter background on
  /// other platforms).
  flowingBackground;

  /// Disabled at build time via `--dart-define` (see [PerfFlags]); cannot be
  /// turned back on at runtime.
  bool get compileTimeOff => switch (this) {
    DebugToggle.lyricsMask => PerfFlags.noLyricsMask,
    DebugToggle.glassBackdrop => PerfFlags.noBackdrop,
    DebugToggle.flowingBackground => PerfFlags.staticBackground,
    _ => false,
  };
}

/// Runtime temporary off state. Kept in memory only: everything comes back on
/// after an app restart, so nothing is left off by accident.
class DebugToggles extends ChangeNotifier {
  DebugToggles._();

  static final DebugToggles instance = DebugToggles._();

  final Set<DebugToggle> _off = <DebugToggle>{};

  /// Whether [toggle] is currently "off" (turned off at runtime, or at build
  /// time).
  bool isOff(DebugToggle toggle) =>
      toggle.compileTimeOff || _off.contains(toggle);

  /// Whether any item is turned off at runtime (excluding build-time ones).
  bool get anyOff => _off.isNotEmpty;

  void setOff(DebugToggle toggle, bool off) {
    final changed = off ? _off.add(toggle) : _off.remove(toggle);
    if (changed) notifyListeners();
  }

  void reset() {
    if (_off.isEmpty) return;
    _off.clear();
    notifyListeners();
  }

  /// Read in build: registers a dependency so it rebuilds when toggles change.
  /// Falls back to the global instance without a [DebugTogglesScope] (e.g. in
  /// unit tests).
  static DebugToggles of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<DebugTogglesScope>()
          ?.notifier ??
      instance;
}

class DebugTogglesScope extends InheritedNotifier<DebugToggles> {
  const DebugTogglesScope({
    super.key,
    required DebugToggles toggles,
    required super.child,
  }) : super(notifier: toggles);
}

/// Mounted in MaterialApp.builder: provides [DebugToggles] and merges "turn
/// off all transition animations" into the global
/// MediaQuery.disableAnimations via [builder]'s `motionOff`.
class DebugTogglesBinding extends StatelessWidget {
  const DebugTogglesBinding({super.key, required this.builder});

  final Widget Function(BuildContext context, bool motionOff) builder;

  @override
  Widget build(BuildContext context) => DebugTogglesScope(
    toggles: DebugToggles.instance,
    child: ListenableBuilder(
      listenable: DebugToggles.instance,
      builder: (context, _) =>
          builder(context, DebugToggles.instance.isOff(DebugToggle.allMotion)),
    ),
  );
}
