import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/l10n.dart';
import '../../../../models/shortcut_settings.dart';
import '../../../../providers/preferences_provider.dart';
import '../../../../theme/flutify_tokens.dart';
import '../../../shell/desktop/desktop_integration.dart';
import '../../../shell/desktop/desktop_window.dart';
import '../../../widgets/app_button.dart';
import '../../../widgets/app_modal.dart';
import '../../../widgets/app_switch.dart';
import '../../../widgets/flutify_dialog.dart';
import '../../../widgets/keyboard_shortcuts.dart';
import '../../../widgets/track_menu.dart';

/// Keyboard shortcuts (under "About" in settings): rebinding, global shortcuts,
/// and a list of keys that can't be changed.
///
/// Tap a keycap to start recording; pressing a new combination saves it; Esc
/// cancels, Backspace clears. Modifier keycaps are rendered per platform (⌘/⌥
/// on macOS, Ctrl/Alt elsewhere); see [PlatformShortcuts].
class ShortcutsDialog extends StatefulWidget {
  const ShortcutsDialog({super.key});

  static Future<void> show(BuildContext context) => showAppDialog<void>(
    context: context,
    builder: (_) => const ShortcutsDialog(),
  );

  static String labelOf(AppLocalizations l10n, AppShortcut action) =>
      switch (action) {
        AppShortcut.playPause => l10n.shortcutPlayPause,
        AppShortcut.next => l10n.shortcutNext,
        AppShortcut.previous => l10n.shortcutPrevious,
        AppShortcut.volumeUp => l10n.shortcutVolumeUp,
        AppShortcut.volumeDown => l10n.shortcutVolumeDown,
        AppShortcut.shuffle => l10n.shortcutShuffle,
        AppShortcut.repeat => l10n.shortcutRepeat,
        AppShortcut.search => l10n.shortcutSearch,
        AppShortcut.back => l10n.shortcutBack,
        AppShortcut.forward => l10n.shortcutForward,
        AppShortcut.immersive => l10n.shortcutImmersive,
        AppShortcut.superScreen => l10n.superScreenTitle,
      };

  /// Keys that can't be changed: the fixed keys in full-screen lyrics and the
  /// letter keys used while hovering a track.
  static List<(List<String>, String)> fixedEntries(AppLocalizations l10n) => [
    // macOS also has ⌘⇧F (on Mac keyboards F11 defaults to "Show Desktop" and
    // needs fn)
    if (PlatformShortcuts.useMeta) (['⌘', '⇧', 'F'], l10n.shortcutImmersive),
    (['F11'], l10n.shortcutImmersiveMode),
    (['Esc'], l10n.shortcutExitImmersive),
    // Track shortcuts (TrackHotkeys): press a key while hovering over a track
    // row
    for (final action in TrackAction.values)
      if (action.hint != null)
        (
          PlatformShortcuts.keyCaps(action.hint!),
          l10n.shortcutOnHoveredTrack(_trackLabel(l10n, action)),
        ),
  ];

  static String _trackLabel(AppLocalizations l10n, TrackAction action) =>
      switch (action) {
        TrackAction.addToPlaylist => l10n.trackAddToPlaylist,
        TrackAction.like => l10n.likeAdd,
        TrackAction.queue => l10n.trackAddToQueue,
        TrackAction.sleepTimer => l10n.sleepTimer,
        TrackAction.artist => l10n.trackGoToArtist(1),
        TrackAction.album => l10n.trackGoToAlbum,
        TrackAction.radio => l10n.trackGoToRadio,
        TrackAction.credits => l10n.trackViewCredits,
        TrackAction.download =>
          l10n.localeName.startsWith('zh')
              ? '下载歌曲和歌词'
              : 'Download song & lyrics',
        TrackAction.share => l10n.commonShare,
      };

  @override
  State<ShortcutsDialog> createState() => _ShortcutsDialogState();
}

class _ShortcutsDialogState extends State<ShortcutsDialog> {
  /// The entry being recorded: (action, whether global).
  (AppShortcut, bool)? _recording;
  String? _problem;

  void _save(ShortcutSettings next) {
    final provider = context.read<PreferencesProvider?>();
    provider?.update(provider.prefs.copyWith(shortcuts: next));
  }

  void _start(AppShortcut action, bool global) => setState(() {
    _recording = (action, global);
    _problem = null;
  });

  void _stop() => setState(() => _recording = null);

  void _onKey(KeyDownEvent event) {
    final target = _recording;
    if (target == null) return;
    final (action, global) = target;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) return _stop();
    final settings = AppShortcuts.of(context);
    if (!global &&
        (key == LogicalKeyboardKey.backspace ||
            key == LogicalKeyboardKey.delete)) {
      _save(settings.copyWith(local: {...settings.local, action: null}));
      return _stop();
    }
    if (_modifiers.contains(key)) return; // wait for the main key
    final kb = HardwareKeyboard.instance;
    final combo = KeyCombo(
      key.keyId,
      physicalId: event.physicalKey.usbHidUsage,
      control: kb.isControlPressed,
      alt: kb.isAltPressed,
      shift: kb.isShiftPressed,
      meta: kb.isMetaPressed,
    );
    final l10n = context.l10n;
    if (!combo.usableFor(action, global: global)) {
      setState(() => _problem = l10n.shortcutNeedsModifier);
      return;
    }
    if (global && GlobalHotkeys.systemKeyOf(combo) == null) {
      setState(() => _problem = l10n.shortcutUnsupportedKey);
      return;
    }
    final owner = AppShortcuts.ownerOf(
      settings,
      combo,
      except: action,
      global: global,
    );
    if (owner != null) {
      setState(
        () => _problem = l10n.shortcutConflict(
          ShortcutsDialog.labelOf(l10n, owner),
        ),
      );
      return;
    }
    _save(
      global
          ? settings.copyWith(
              global: {...settings.effectiveGlobal, action: combo},
            )
          : settings.copyWith(local: {...settings.local, action: combo}),
    );
    _stop();
  }

  static final Set<LogicalKeyboardKey> _modifiers = {
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlRight,
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.altRight,
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.metaRight,
  };

  Widget _row(BuildContext context, String label, Widget keys) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
          ),
          const SizedBox(width: 16),
          keys,
        ],
      ),
    );
  }

  Widget _editable(AppShortcut action, KeyCombo? combo, bool global) {
    final recording = _recording == (action, global);
    return _ComboButton(
      caps: combo == null ? null : AppShortcuts.capsOf(combo),
      recording: recording,
      onTap: () => recording ? _stop() : _start(action, global),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final settings =
        context.select<PreferencesProvider?, ShortcutSettings?>(
          (p) => p?.prefs.shortcuts,
        ) ??
        const ShortcutSettings();
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return FlutifyDialog(
      title: l10n.settingsShortcuts,
      content: Material(
        type: MaterialType.transparency,
        child: SizedBox(
          width: 460,
          child: Focus(
            autofocus: true,
            onKeyEvent: (_, event) {
              if (_recording == null) return KeyEventResult.ignored;
              if (event is KeyDownEvent) _onKey(event);
              return KeyEventResult.handled;
            },
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.shortcutEditHint, style: muted),
                  if (_problem != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      _problem!,
                      style: muted?.copyWith(color: theme.colorScheme.error),
                    ),
                  ],
                  const SizedBox(height: 6),
                  for (final action in AppShortcut.values)
                    _row(
                      context,
                      ShortcutsDialog.labelOf(l10n, action),
                      _editable(
                        action,
                        AppShortcuts.comboOf(settings, action),
                        false,
                      ),
                    ),
                  if (DesktopWindow.enabled && GlobalHotkeys.supported) ...[
                    const Divider(height: 24),
                    _row(
                      context,
                      l10n.shortcutGlobalSection,
                      AppSwitch(
                        value: settings.globalEnabled,
                        onChanged: (v) =>
                            _save(settings.copyWith(globalEnabled: v)),
                      ),
                    ),
                    Text(l10n.shortcutGlobalHint, style: muted),
                    if (settings.globalEnabled)
                      for (final action in AppShortcut.values)
                        if (action.supportsGlobal)
                          _row(
                            context,
                            ShortcutsDialog.labelOf(l10n, action),
                            _editable(
                              action,
                              settings.effectiveGlobal[action],
                              true,
                            ),
                          ),
                  ],
                  const Divider(height: 24),
                  for (final (keys, label) in ShortcutsDialog.fixedEntries(
                    l10n,
                  ))
                    _row(context, label, _Caps(keys)),
                ],
              ),
            ),
          ),
        ),
      ),
      actions: [
        AppButton.text(
          onPressed: () => _save(const ShortcutSettings()),
          child: Text(l10n.shortcutResetAll),
        ),
        AppButton.filled(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.commonClose),
        ),
      ],
    );
  }
}

/// A tappable group of keycaps: shows a hint while recording, and "Not set"
/// when nothing is assigned.
class _ComboButton extends StatelessWidget {
  final List<String>? caps;
  final bool recording;
  final VoidCallback onTap;

  const _ComboButton({
    required this.caps,
    required this.recording,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme.labelMedium;
    return InkWell(
      borderRadius: context.tokens.radius(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: recording
            ? Text(
                l10n.shortcutPressKeys,
                style: text?.copyWith(color: scheme.primary),
              )
            : caps == null
            ? Text(
                l10n.shortcutNone,
                style: text?.copyWith(color: scheme.onSurfaceVariant),
              )
            : _Caps(caps!),
      ),
    );
  }
}

class _Caps extends StatelessWidget {
  final List<String> keys;

  const _Caps(this.keys);

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < keys.length; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          _KeyCap(keys[i]),
        ],
      ],
    );
  }
}

/// Keycap: a light recessed background + monospaced digits, similar to the
/// shortcut labels in macOS menus.
class _KeyCap extends StatelessWidget {
  final String label;

  const _KeyCap(this.label);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Container(
      constraints: const BoxConstraints(minWidth: 28),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: context.tokens.radius(6),
        border: Border(
          bottom: BorderSide(color: colorScheme.outlineVariant, width: 1.5),
        ),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: theme.textTheme.labelMedium?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
