import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:uni_platform/uni_platform.dart';

import '../../../models/shortcut_settings.dart';
import 'desktop_window.dart';

/// Global hotkeys: registered with the system, so they work even when the
/// window is not in the foreground.
class GlobalHotkeys {
  GlobalHotkeys._();

  static ShortcutSettings? _applied;

  /// Not supported on Linux: see
  /// packages/hotkey_manager_linux/FLUTIFY_PATCH.md.
  static bool get supported =>
      !kIsWeb && (Platform.isWindows || Platform.isMacOS);

  /// The physical key used when registering [combo] with the system; null when
  /// the system has no matching key code.
  ///
  /// This check must come first: when the Windows plugin can't get a key code
  /// it throws an uncaught C++ exception and the whole process exits. And since
  /// the binding is already saved in settings, every later launch would crash
  /// again on registration (issue #48).
  static PhysicalKeyboardKey? systemKeyOf(KeyCombo combo) {
    final physical = combo.physicalId;
    final key = physical != null
        ? PhysicalKeyboardKey(physical)
        : combo.key.physicalKey;
    return key?.keyCode == null ? null : key;
  }

  /// Re-registers according to [settings]; does nothing if nothing changed.
  /// [handlers] provides the callback for each action. Returns the actions that
  /// failed to register (usually because another app already holds them).
  static Future<List<AppShortcut>> apply(
    ShortcutSettings settings,
    Map<AppShortcut, VoidCallback> handlers,
  ) async {
    if (!supported || !DesktopWindow.enabled || settings == _applied) {
      return const [];
    }
    _applied = settings;
    final failed = <AppShortcut>[];
    try {
      await hotKeyManager.unregisterAll();
    } catch (e) {
      debugPrint('[hotkey] 注销失败：$e');
    }
    if (!settings.globalEnabled) return failed;
    for (final entry in settings.effectiveGlobal.entries) {
      final handler = handlers[entry.key];
      if (handler == null) continue;
      final combo = entry.value;
      final key = systemKeyOf(combo);
      if (key == null) {
        debugPrint('[hotkey] ${entry.key.name} 的按键系统无法注册，已跳过');
        failed.add(entry.key);
        continue;
      }
      try {
        await hotKeyManager.register(
          HotKey(
            identifier: entry.key.name,
            key: key,
            modifiers: [
              if (combo.control) HotKeyModifier.control,
              if (combo.alt) HotKeyModifier.alt,
              if (combo.shift) HotKeyModifier.shift,
              if (combo.meta) HotKeyModifier.meta,
            ],
          ),
          keyDownHandler: (_) => handler(),
        );
      } catch (e) {
        debugPrint('[hotkey] ${entry.key.name} 注册失败：$e');
        failed.add(entry.key);
      }
    }
    return failed;
  }
}

/// Windows system tray: shows an icon once "minimize to tray on close" is
/// enabled; its context menu controls playback and quitting.
class DesktopTray with TrayListener {
  DesktopTray._();

  static final DesktopTray instance = DesktopTray._();

  static const String _iconAsset = 'assets/tray/tray.ico';

  bool _shown = false;
  Map<String, VoidCallback> _actions = const {};

  static bool get supported => !kIsWeb && Platform.isWindows;

  /// Shows or removes the tray icon according to [enabled], and updates the
  /// close button's behavior to match.
  Future<void> apply({
    required bool enabled,
    required List<(String, String?, VoidCallback)> items,
  }) async {
    if (!supported || !DesktopWindow.enabled) return;
    DesktopWindow.closeToTray = enabled;
    if (!enabled) {
      if (!_shown) return;
      _shown = false;
      trayManager.removeListener(this);
      await trayManager.destroy();
      return;
    }
    try {
      if (!_shown) {
        _shown = true;
        trayManager.addListener(this);
        await trayManager.setIcon(_iconAsset);
        await trayManager.setToolTip('Flutify');
        DesktopWindow.addBeforeCloseHook(trayManager.destroy);
      }
      _actions = {for (final (key, _, action) in items) key: action};
      await trayManager.setContextMenu(
        Menu(
          items: [
            for (final (key, label, _) in items)
              label == null
                  ? MenuItem.separator()
                  : MenuItem(key: key, label: label),
          ],
        ),
      );
    } catch (e) {
      // If the tray can't be created we must not hide the window, otherwise the
      // user can never get it back.
      debugPrint('[tray] 初始化失败：$e');
      DesktopWindow.closeToTray = false;
    }
  }

  @override
  void onTrayIconMouseDown() => DesktopWindow.showWindow();

  @override
  void onTrayIconRightMouseDown() => trayManager.popUpContextMenu();

  @override
  void onTrayMenuItemClick(MenuItem menuItem) => _actions[menuItem.key]?.call();
}
