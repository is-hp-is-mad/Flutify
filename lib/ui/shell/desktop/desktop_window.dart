import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../../../core/render/ui_scale.dart';
import '../../../models/app_preferences.dart';
import '../../../services/storage/preferences_store.dart';
import 'window_bounds_memory.dart';
import 'window_frame.dart';

/// Desktop window chrome: hides the system title bar and lets the top bar draw
/// its own (drag area + minimize / maximize / close). macOS keeps the native
/// traffic light buttons floating at the top left of the window (see the
/// windowButtonVisibility branch in init) and doesn't render the Windows-style
/// custom window buttons.
///
/// Only enabled in real runs on Windows / macOS / Linux; in widget tests and on
/// mobile [enabled] is false, so the top bar renders no window buttons and no
/// native channel is called.
class DesktopWindow {
  DesktopWindow._();

  static bool _enabled = false;

  /// Whether the custom title bar is active.
  static bool get enabled => debugEnabledOverride ?? _enabled;

  /// For tests: enables real window gestures, with the test taking over the
  /// window_manager native channel.
  @visibleForTesting
  static bool? debugEnabledOverride;

  /// Whether we run in "native macOS window buttons" mode: the native traffic
  /// lights float at the top left, the red close button only hides the window
  /// (music keeps playing) and actually quitting goes through Cmd+Q. Window
  /// chrome, shortcuts and the native menu all branch on this. Depends on
  /// [enabled], so it is always false in widget tests (init never runs).
  static bool get macNativeWindow =>
      debugMacNativeWindowOverride ?? (_enabled && !kIsWeb && Platform.isMacOS);

  /// For tests: simulate or disable "native macOS window buttons" mode on any
  /// platform (the ⌘ shortcuts, native menu bar and other branches).
  @visibleForTesting
  static bool? debugMacNativeWindowOverride;

  /// Width taken by the native macOS traffic lights at the top left; content on
  /// the left of the top bar / narrow-window title strip must leave room for
  /// it. Covers the traffic lights' ~20pt left margin plus the three buttons
  /// and their spacing (see TrafficLightAligner).
  static const double macTrafficLightsInset = 96;

  /// [macTrafficLightsInset] in the app's layout: the system draws them at the
  /// same size whatever [UiScale] is.
  static double macTrafficLightsInsetOf(BuildContext context) {
    // Changes together with the scale
    MediaQuery.devicePixelRatioOf(context);
    return UiScale.fromWindow(macTrafficLightsInset);
  }

  /// Keeps the traffic lights on the center line of the custom top bar, which
  /// gets taller and lower with [UiScale].
  static void _alignTrafficLights() {
    const MethodChannel('flutify/window')
        .invokeMethod<void>(
          'setTitleBarHeight',
          UiScale.toWindow(WindowFrame.captionHeightMac),
        )
        .catchError((Object _) {});
  }

  /// Minimum window size: can shrink to phone width; below
  /// `ShellBreakpoints.desktop` it switches to the mobile layout, which makes
  /// it easy to debug the phone UI directly on desktop.
  static const Size minimumSize = Size(360, 600);

  /// Whether the window is currently in system full screen (immersive lyrics);
  /// in full screen `WindowFrame` hides the window buttons and title strip.
  static final ValueNotifier<bool> fullScreen = ValueNotifier(false);

  /// A system full-screen switch is in progress (including the size refresh
  /// after leaving).
  ///
  /// Rendering a BackdropFilter during this time makes the engine compositor
  /// hit an access violation while the window is resized (flutter_windows.dll
  /// 0xc0000005; the WER dump confirms the whole stack is inside the engine).
  /// `LiquidGlass` listens to this and temporarily degrades to unblurred glass
  /// during the switch.
  static final ValueNotifier<bool> fullscreenTransition = ValueNotifier(false);

  /// Immersive lyrics are shown "filling the window only": `WindowFrame` adds
  /// no narrow-window title strip and the window buttons float at the top right
  /// in their dark style (the immersive background is always dark).
  static final ValueNotifier<bool> immersiveWindow = ValueNotifier(false);

  /// Call before runApp. When "remember window size and position" is on, the
  /// window is placed at its last position before it is shown (so it doesn't
  /// flash and then jump).
  static Future<void> init(PreferencesStore storage) async {
    if (kIsWeb ||
        !(Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
      return;
    }
    await windowManager.ensureInitialized();
    bool remember() =>
        AppPreferences.decode(storage.preferencesJson).rememberWindow;
    final saved = remember()
        ? await WindowBoundsMemory.restorable(storage, minimumSize: minimumSize)
        : null;
    final options = WindowOptions(
      size: saved?.rect.size ?? const Size(1360, 860),
      minimumSize: minimumSize,
      center: saved == null,
      title: 'Flutify',
      titleBarStyle: TitleBarStyle.hidden,
      // On macOS, keep the native traffic lights (red/yellow/green) floating at
      // the top left when the title bar is hidden; Windows / Linux draw all
      // window buttons themselves.
      windowButtonVisibility: Platform.isMacOS,
    );
    await windowManager.waitUntilReadyToShow(options, () async {
      if (saved != null) await windowManager.setPosition(saved.rect.topLeft);
      await windowManager.show();
      await windowManager.focus();
      // Maximize must be called after the window is shown: maximizing before
      // that gets overridden by the WindowOptions size, and the app starts at
      // "the normal size from before maximizing" (which looks like position
      // memory is broken). Right after show the window isn't ready yet and an
      // immediate maximize may be dropped, so wait a moment and retry once.
      if (saved?.maximized ?? false) {
        await Future<void>.delayed(const Duration(milliseconds: 120));
        await windowManager.maximize();
        if (!await windowManager.isMaximized()) {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          await windowManager.maximize();
        }
      }
    });
    // The listener is held by windowManager and lives as long as the process.
    final memory = WindowBoundsMemory(
      storage,
      minimumSize: minimumSize,
      enabled: remember,
      fullScreen: () => fullScreen.value,
    )..attach();
    _boundsMemory = memory;
    // Closing the window within 500ms of a move / resize would lose the last
    // position, so save once more before closing.
    addBeforeCloseHook(memory.saveNow);
    // Intercept close (window button / Alt+F4 / taskbar) and run the cleanup
    // hooks before destroying the window. The red close button on macOS only
    // hides the window (see _CloseGuard); actually quitting comes from the menu
    // / Cmd+Q.
    await windowManager.setPreventClose(true);
    windowManager.addListener(_CloseGuard());
    if (Platform.isMacOS) windowManager.addListener(_FullScreenSync());
    // macOS: run the same cleanup hooks before Cmd+Q / quitting from the menu
    // (not when the red button hides the window, since the app is still
    // running). The listener is registered as a WidgetsBindingObserver, held by
    // the binding, and lives as long as the process.
    if (Platform.isMacOS) {
      AppLifecycleListener(onExitRequested: _onExitRequested);
      UiScale.factor.addListener(_alignTrafficLights);
    }
    _enabled = true;
  }

  /// Window position memory; macOS also saves once before hiding the window.
  static WindowBoundsMemory? _boundsMemory;

  /// Cleanup before hiding the window (red close button on macOS): only saves
  /// the window position, without running the heavy [addBeforeCloseHook] hooks
  /// (unregistering Connect, saving the playback session etc. wait for a real
  /// quit).
  static Future<void> _runBeforeHide() =>
      _boundsMemory?.saveNow() ?? Future.value();

  /// Windows: the close button only hides the window to the tray (true only
  /// while the tray icon exists, see `DesktopTray`).
  static bool closeToTray = false;

  static bool _quitting = false;

  /// Really quit (tray menu): run the cleanup, then destroy the window instead
  /// of hiding it to the tray.
  static Future<void> quit() {
    _quitting = true;
    return windowManager.close();
  }

  /// Restores the window from the tray.
  static Future<void> showWindow() async {
    await windowManager.show();
    await windowManager.focus();
  }

  static bool _exitRequested = false;

  /// macOS quit request (Cmd+Q / Quit from the Dock menu / the "Quit Flutify"
  /// menu item): first run the cleanup registered via [addBeforeCloseHook] in
  /// parallel (save the playback session, unregister the Connect device,
  /// persist tokens, save the window position...), then let the system quit.
  static Future<AppExitResponse> _onExitRequested() async {
    // Re-entry (Cmd+Q pressed repeatedly): let this one through; cleanup runs
    // only once.
    if (_exitRequested) return AppExitResponse.exit;
    _exitRequested = true;
    await _runBeforeClose();
    return AppExitResponse.exit;
  }

  static final List<(Future<void> Function(), Duration)> _beforeClose = [];

  /// Cleanup to finish before the window closes (e.g. saving playback
  /// progress). Each hook gets at most [timeout]; the window closes anyway on
  /// timeout. All hooks run in parallel.
  static void addBeforeCloseHook(
    Future<void> Function() hook, {
    Duration timeout = _closeTimeout,
  }) => _beforeClose.add((hook, timeout));

  static const Duration _closeTimeout = Duration(milliseconds: 800);

  static Future<void> _runBeforeClose() async {
    await Future.wait([
      for (final (hook, timeout) in _beforeClose)
        Future.sync(hook).timeout(timeout).catchError((Object _) {}),
    ]);
  }

  /// Update confirmation uses the same session-saving hooks as normal exit.
  static Future<void> closeForUpdate() async {
    if (!_enabled || !Platform.isWindows) return;
    _quitting = true;
    await windowManager.close();
  }

  /// Brings the window to the front (restoring it first if minimized). Used by
  /// the taskbar lyrics "Open Flutify" action.
  static Future<void> bringToFront() async {
    if (!_enabled) return;
    if (await windowManager.isMinimized()) await windowManager.restore();
    await windowManager.show();
    await windowManager.focus();
  }

  /// Brings the window back when it is minimized or hidden in the tray; leaves
  /// it alone when it is only covered by other windows. The program in use
  /// keeps the keyboard.
  static Future<void> reveal() async {
    if (!_enabled) return;
    if (await windowManager.isMinimized() || !await windowManager.isVisible()) {
      await windowManager.show(inactive: true);
      if (await windowManager.isMinimized()) await windowManager.restore();
    }
  }

  static Future<void> toggleMaximize() async {
    if (await windowManager.isMaximized()) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
  }

  /// Enters / leaves system full screen (used by immersive lyrics). Does
  /// nothing when the custom title bar isn't enabled (tests, mobile).
  static Future<void> setFullScreen(bool value) async {
    if (!_enabled) return;
    fullScreen.value = value;
    if (await windowManager.isFullScreen() == value) return;
    // Pause all background blur during the switch (including the two setSize
    // refreshes after leaving) to avoid the engine compositor crash.
    _holdGlass();
    try {
      // Wait until Flutter has actually drawn a frame "without BackdropFilter"
      // before letting native code change the window: previously the flag was
      // set and native was called in the same microtask, so the previous
      // frame's BackdropFilter was still in the layer tree when the window
      // resized, which is exactly the crash window (0xc0000005).
      await _afterGlassDropped();
      await windowManager.setFullScreen(value);
      if (!value) await _refreshFrame();
    } finally {
      // Restore the blur only once the native size and the last frame have
      // settled.
      Future<void>.delayed(const Duration(milliseconds: 300), _releaseGlass);
    }
  }

  /// Hold count for pausing glass blur: several places (route exit, full-screen
  /// switch) can hold it at once, and blur resumes only after all release it.
  static int _glassHolds = 0;

  static void _holdGlass() {
    _glassHolds++;
    fullscreenTransition.value = true;
  }

  static void _releaseGlass() {
    if (_glassHolds > 0) _glassHolds--;
    if (_glassHolds == 0) fullscreenTransition.value = false;
  }

  /// Waits two frames: the first rebuilds LiquidGlass without BackdropFilter,
  /// the second makes sure that has been submitted to the compositor.
  static Future<void> _afterGlassDropped() async {
    final binding = WidgetsBinding.instance;
    // A minimized or occluded window may not produce frames: wait at most 300ms
    // so the switch can't hang.
    await (() async {
      await binding.endOfFrame;
      await binding.endOfFrame;
    })().timeout(const Duration(milliseconds: 300), onTimeout: () {});
  }

  /// Call before closing immersive lyrics: first degrades the glass to no blur
  /// and waits for that to land before returning, so neither the route fade-out
  /// (a BackdropFilter inside an Opacity layer) nor the following full-screen
  /// exit runs into it. Restores automatically after [hold]; if a full-screen
  /// switch happens meanwhile, it waits for that to finish too.
  static Future<void> dropGlassForExit({
    Duration hold = const Duration(milliseconds: 900),
  }) async {
    if (!_enabled) return;
    _holdGlass();
    Future<void>.delayed(hold, _releaseGlass);
    await _afterGlassDropped();
  }

  /// Forces the native window to recompute its frame and relayout the Flutter
  /// view after leaving full screen.
  ///
  /// On Windows, window_manager only records "entered full screen" when it gets
  /// SIZE_MAXIMIZED. Entering full screen from a normal window sends
  /// SIZE_RESTORED instead, so the state isn't recorded, and on exit the child
  /// view refresh is skipped: the client area keeps its full-screen size and
  /// large black borders show. Temporarily widening by 1 and changing it back
  /// triggers two WM_SIZE messages so the child view fits the new client area.
  static Future<void> _refreshFrame() async {
    if (!Platform.isWindows) return;
    // Wait for the native restore to settle: if the window was maximized before
    // entering full screen, the plugin asynchronously sends SC_MAXIMIZE again.
    await Future<void>.delayed(const Duration(milliseconds: 80));
    if (await windowManager.isFullScreen() ||
        await windowManager.isMaximized()) {
      return;
    }
    final size = await windowManager.getSize();
    await windowManager.setSize(Size(size.width + 1, size.height));
    await windowManager.setSize(size);
  }
}

/// On a close request, first run the cleanup registered via
/// [DesktopWindow.addBeforeCloseHook], then actually destroy the window. macOS
/// exception: the red close button only hides the window (the macOS music app
/// convention; music keeps playing) and the window position is still saved.
/// Reopening is handled natively by the Dock reopen
/// (applicationShouldHandleReopen); for really quitting see the
/// AppLifecycleListener in [DesktopWindow._exitRequested].
class _CloseGuard with WindowListener {
  bool _closing = false;

  @override
  Future<void> onWindowClose() async {
    if (_closing) return;
    _closing = true;
    if (Platform.isMacOS) {
      await DesktopWindow._runBeforeHide();
      await _leaveFullScreen();
      await windowManager.hide();
      // The window is only hidden and the app is still alive: release the latch
      // so the next close (or hide) still triggers.
      _closing = false;
      return;
    }
    if (DesktopWindow.closeToTray && !DesktopWindow._quitting) {
      await DesktopWindow._runBeforeHide();
      await _leaveFullScreen();
      await windowManager.hide();
      _closing = false;
      return;
    }
    await DesktopWindow._runBeforeClose();
    await windowManager.destroy();
  }

  /// Hiding directly while in native full screen leaves a black full-screen
  /// desktop space behind and [DesktopWindow.fullScreen] stuck at true: leave
  /// full screen first, wait for the exit animation to finish (polling, at most
  /// 2s), then hide.
  static Future<void> _leaveFullScreen() async {
    if (!await windowManager.isFullScreen()) {
      DesktopWindow.fullScreen.value = false;
      return;
    }
    await DesktopWindow.setFullScreen(false);
    final deadline = DateTime.now().add(const Duration(seconds: 2));
    while (await windowManager.isFullScreen() &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    // When isFullScreen flips the exit animation is still wrapping up; calling
    // orderOut right away occasionally leaves an empty space behind.
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }
}

/// macOS: the green button, "Window → Enter Full Screen" and ⌃⌘F toggle full
/// screen directly in the system without going through
/// [DesktopWindow.setFullScreen]. Syncs the native full-screen state back to
/// [DesktopWindow.fullScreen] (used by window position memory, the
/// narrow-window title strip and immersive lyrics).
class _FullScreenSync with WindowListener {
  @override
  void onWindowEnterFullScreen() => DesktopWindow.fullScreen.value = true;

  @override
  void onWindowLeaveFullScreen() => DesktopWindow.fullScreen.value = false;
}

/// Window drag area: press and drag to move the window, double-click to
/// maximize / restore (Windows title bar behavior). Returns the child unchanged
/// when the custom title bar isn't enabled.
class WindowDragArea extends StatelessWidget {
  final Widget child;

  const WindowDragArea({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    if (!DesktopWindow.enabled) return child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: (_) => windowManager.startDragging(),
      onDoubleTap: DesktopWindow.toggleMaximize,
      child: child,
    );
  }
}
