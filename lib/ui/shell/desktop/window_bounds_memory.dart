import 'dart:async';
import 'dart:ui';

import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

import '../../../services/storage/preferences_store.dart';
import 'saved_window_bounds.dart';

/// Desktop window position / size memory ("Remember window size and position"
/// in the settings page's "Startup" section).
///
/// - On startup [restorable] reads the last position and checks that the
///   current displays can still show the window;
/// - While running, listens for move / resize / maximize and writes to disk
///   500ms after changes stop (no repeated writes while dragging);
/// - Doesn't record during system full screen (immersive lyrics) or while
///   minimized, so the full-screen size is never taken as the window size.
class WindowBoundsMemory with WindowListener {
  final PreferencesStore _storage;
  final Size _minimumSize;

  /// Whether memory is currently enabled (read before every write, so recording
  /// stops as soon as it is turned off in settings).
  final bool Function() _enabled;

  /// Whether the window is in immersive system full screen.
  final bool Function() _fullScreen;

  Timer? _debounce;

  WindowBoundsMemory(
    this._storage, {
    required this._minimumSize,
    required this._enabled,
    required this._fullScreen,
  });

  /// Reads a restorable position; returns null when nothing is recorded, the
  /// data is corrupt, or the window would land outside every display.
  static Future<SavedWindowBounds?> restorable(
    PreferencesStore storage, {
    required Size minimumSize,
  }) async {
    final saved = SavedWindowBounds.decode(
      storage.windowBoundsJson,
      minimumSize: minimumSize,
    );
    if (saved == null) return null;
    try {
      final displays = await screenRetriever.getAllDisplays();
      final areas = [
        for (final d in displays)
          (d.visiblePosition ?? Offset.zero) & (d.visibleSize ?? d.size),
      ];
      return saved.isReachableOn(areas) ? saved : null;
    } catch (_) {
      return null;
    }
  }

  void attach() => windowManager.addListener(this);

  void detach() {
    _debounce?.cancel();
    windowManager.removeListener(this);
  }

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), _save);
  }

  /// Saves immediately (called before closing the window, skipping the
  /// debounce).
  Future<void> saveNow() {
    _debounce?.cancel();
    return _save();
  }

  Future<void> _save() async {
    if (!_enabled() || _fullScreen()) return;
    try {
      if (await windowManager.isFullScreen() ||
          await windowManager.isMinimized()) {
        return;
      }
      final maximized = await windowManager.isMaximized();
      // When maximized, keep the previous normal window position and only
      // update the maximized flag.
      final previous = SavedWindowBounds.decode(
        _storage.windowBoundsJson,
        minimumSize: _minimumSize,
      );
      final rect = maximized ? previous?.rect : await windowManager.getBounds();
      if (rect == null) return;
      await _storage.setWindowBoundsJson(
        SavedWindowBounds(rect, maximized: maximized).encode(),
      );
    } catch (_) {
      // Ignore when the native channel is unavailable (tests / while closing).
    }
  }

  @override
  void onWindowMoved() => _schedule();

  @override
  void onWindowResized() => _schedule();

  @override
  void onWindowMaximize() => _schedule();

  @override
  void onWindowUnmaximize() => _schedule();
}
