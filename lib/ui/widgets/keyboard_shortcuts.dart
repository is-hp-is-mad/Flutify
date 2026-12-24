import 'package:flutter/services.dart'
    show KeyEvent, HardwareKeyboard, LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../models/shortcut_settings.dart';
import '../../providers/preferences_provider.dart';
import '../shell/desktop/desktop_window.dart';

/// Per-platform strategy and hint text rendering for desktop shortcuts.
///
/// In real macOS desktop runs ([DesktopWindow.macNativeWindow]) the primary
/// modifier is ⌘ (Cmd) instead of Ctrl, and hint text is laid out compactly
/// following macOS conventions (⌘K / ⌥⇧B). Windows / Linux / tests
/// (DesktopWindow not initialized) always keep the Ctrl / Alt versions,
/// behaving byte-for-byte as before.
///
/// Plain single-key shortcuts (Space, F11, Esc, letter keys on a hovered track)
/// don't go through here and are the same on every platform.
abstract final class PlatformShortcuts {
  /// Whether the primary modifier is macOS's meta (⌘).
  static bool get useMeta => DesktopWindow.macNativeWindow;

  /// Platform shortcut for "primary modifier + [key]": ⌘+key on macOS, Ctrl+key
  /// elsewhere.
  static SingleActivator primary(
    LogicalKeyboardKey key, {
    bool shift = false,
  }) => SingleActivator(key, control: !useMeta, meta: useMeta, shift: shift);

  /// Replaces modifier names with per-platform keycap labels: Ctrl → ⌘ / Ctrl,
  /// Alt → ⌥ / Alt, Shift → ⇧ / Shift.
  static String cap(String key) => switch (key) {
    'Ctrl' => useMeta ? '⌘' : key,
    'Alt' => useMeta ? '⌥' : key,
    'Shift' => useMeta ? '⇧' : key,
    _ => key,
  };

  /// Splits a shortcut hint into a keycap sequence (for the shortcut list):
  /// both 'Ctrl K' and 'Alt+Shift+B' work, with modifier names replaced per
  /// platform (see [cap]).
  static List<String> keyCaps(String hint) => [
    for (final token in hint.split(RegExp(r'[+ ]')))
      if (token.isNotEmpty) cap(token),
  ];

  /// Single-line shortcut hint (for labels on the right of menus): on macOS, by
  /// convention, separators are dropped and modifiers packed in ⌥⇧⌘ order
  /// ('Ctrl K' → ⌘K, 'Alt+Shift+B' → ⌥⇧B); other platforms return it as-is.
  static String hintText(String hint) {
    if (!useMeta) return hint;
    final caps = keyCaps(hint);
    caps.sort(_macCapOrder);
    return caps.join();
  }

  /// macOS modifier display order: ⌥(0) ⇧(1) ⌘(2), other keys last.
  static int _macRank(String capStr) => switch (capStr) {
    '⌥' => 0,
    '⇧' => 1,
    '⌘' => 2,
    _ => 3,
  };

  static int _macCapOrder(String a, String b) => _macRank(a) - _macRank(b);
}

/// User-customizable shortcuts: default bindings depend on the platform (the
/// primary modifier on macOS is ⌘).
abstract final class AppShortcuts {
  /// Current settings; environments without a [PreferencesProvider] (such as
  /// tests) use the default bindings.
  static ShortcutSettings of(BuildContext context) =>
      context.read<PreferencesProvider?>()?.prefs.shortcuts ??
      const ShortcutSettings();

  static KeyCombo _primary(LogicalKeyboardKey key) => KeyCombo(
    key.keyId,
    control: !PlatformShortcuts.useMeta,
    meta: PlatformShortcuts.useMeta,
  );

  static KeyCombo defaultOf(AppShortcut action) => switch (action) {
    AppShortcut.playPause => KeyCombo(LogicalKeyboardKey.space.keyId),
    AppShortcut.next => _primary(LogicalKeyboardKey.arrowRight),
    AppShortcut.previous => _primary(LogicalKeyboardKey.arrowLeft),
    AppShortcut.volumeUp => _primary(LogicalKeyboardKey.arrowUp),
    AppShortcut.volumeDown => _primary(LogicalKeyboardKey.arrowDown),
    AppShortcut.shuffle => _primary(LogicalKeyboardKey.keyS),
    AppShortcut.repeat => _primary(LogicalKeyboardKey.keyR),
    AppShortcut.search => _primary(LogicalKeyboardKey.keyK),
    AppShortcut.back => KeyCombo(LogicalKeyboardKey.arrowLeft.keyId, alt: true),
    AppShortcut.forward => KeyCombo(
      LogicalKeyboardKey.arrowRight.keyId,
      alt: true,
    ),
    AppShortcut.immersive => KeyCombo(LogicalKeyboardKey.f11.keyId),
    AppShortcut.superScreen => KeyCombo(
      LogicalKeyboardKey.f11.keyId,
      shift: true,
    ),
  };

  /// The effective binding; null when the user cleared this shortcut.
  static KeyCombo? comboOf(ShortcutSettings settings, AppShortcut action) =>
      settings.local.containsKey(action)
      ? settings.local[action]
      : defaultOf(action);

  static SingleActivator? activator(
    ShortcutSettings settings,
    AppShortcut action,
  ) => comboOf(settings, action)?.activator;

  /// Keycap text, with modifiers replaced per platform (see
  /// [PlatformShortcuts.cap]).
  static List<String> capsOf(KeyCombo combo) => [
    for (final cap in combo.caps)
      cap == 'Meta'
          ? (PlatformShortcuts.useMeta ? '⌘' : 'Win')
          : PlatformShortcuts.cap(cap),
  ];

  /// Whether the key event is exactly [combo] (modifiers must match exactly).
  static bool matches(KeyCombo combo, KeyEvent event) {
    final kb = HardwareKeyboard.instance;
    return event.logicalKey.keyId == combo.keyId &&
        kb.isControlPressed == combo.control &&
        kb.isAltPressed == combo.alt &&
        kb.isShiftPressed == combo.shift &&
        kb.isMetaPressed == combo.meta;
  }

  /// Another action that already uses [combo].
  static AppShortcut? ownerOf(
    ShortcutSettings settings,
    KeyCombo combo, {
    required AppShortcut except,
    required bool global,
  }) {
    for (final action in AppShortcut.values) {
      if (action == except) continue;
      final other = global
          ? settings.effectiveGlobal[action]
          : comboOf(settings, action);
      if (other == combo) return action;
    }
    return null;
  }
}
