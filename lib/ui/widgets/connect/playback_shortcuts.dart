import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../models/shortcut_settings.dart';
import '../../../providers/connect_provider.dart';
import '../../../providers/playback_provider.dart';
import '../keyboard_shortcuts.dart';
import '../toast/app_toast.dart';
import 'connect_actions.dart';

/// Playback keyboard shortcuts (shared by the main window and immersive lyrics,
/// matching Spotify desktop). Modifiers depend on the platform: ⌘ on macOS (see
/// [PlatformShortcuts]), Ctrl elsewhere.
///
/// The control target is decided on each key press
/// ([ConnectActions.isRemoteNow]): when the player bar is in remote mode
/// (playing on another device) the command goes to the remote device, with a
/// toast on failure; otherwise it controls this device. If the remote device
/// doesn't support volume control, volume keys only show a toast.
class PlaybackShortcuts {
  PlaybackShortcuts._();

  static const double _volumeStep = 0.1;

  /// Whether the primary focus is inside an editable text widget (TextField
  /// etc.).
  static bool _isTextInputFocused() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText ||
        ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  /// The play / pause key (Space by default), for `Focus.onKeyEvent`. It can't
  /// go in CallbackShortcuts: that swallows the key on a match, so text fields
  /// could never receive a space. Here it returns ignored while a text field is
  /// focused, letting the key continue to the field.
  static KeyEventResult onSpaceKey(BuildContext context, KeyEvent event) {
    final combo = AppShortcuts.comboOf(
      AppShortcuts.of(context),
      AppShortcut.playPause,
    );
    if (combo == null || !AppShortcuts.matches(combo, event)) {
      return KeyEventResult.ignored;
    }
    if (!combo.hasCommandModifier && _isTextInputFocused()) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) togglePlayPause(context);
    return KeyEventResult.handled;
  }

  /// Play / pause (shared by the Space key and the macOS menu bar): sent to the
  /// remote device in remote mode, otherwise controls this device.
  static void togglePlayPause(BuildContext context) {
    if (ConnectActions.isRemoteNow(context)) {
      final connect = context.read<ConnectProvider>();
      ConnectActions.run(context, () => connect.togglePlayPause());
    } else {
      context.read<PlaybackProvider>().togglePlayPause();
    }
  }

  /// Continues playback where it is paused; does nothing while it is playing.
  static void resume(BuildContext context) {
    final playing = ConnectActions.isRemoteNow(context)
        ? context.read<ConnectProvider>().player.isAudible
        : context.read<PlaybackProvider>().isPlaybackActive;
    if (!playing) togglePlayPause(context);
  }

  /// All playback actions (the keyboard mapping in [bindings] and the macOS
  /// menu bar share the same callbacks).
  static PlaybackShortcutActions actions(BuildContext context) {
    VoidCallback route(
      void Function(PlaybackProvider p) local,
      Future<void> Function(ConnectProvider c) remote,
    ) => () {
      if (ConnectActions.isRemoteNow(context)) {
        final connect = context.read<ConnectProvider>();
        ConnectActions.run(context, () => remote(connect));
      } else {
        local(context.read<PlaybackProvider>());
      }
    };

    VoidCallback volume(double delta) => () {
      if (ConnectActions.isRemoteNow(context)) {
        final connect = context.read<ConnectProvider>();
        final device = connect.activeDevice;
        if (device == null) return;
        if (device.supportsVolume) {
          connect.setVolume(connect.volume + delta);
        } else {
          // Keep only one toast when pressed repeatedly (AppToast replaces the
          // current toast by default).
          AppToast.show(
            context,
            context.l10n.connectVolumeUnsupported(device.name),
            icon: Icons.volume_off_rounded,
            tone: ToastTone.warning,
          );
        }
      } else {
        final playback = context.read<PlaybackProvider>();
        playback.setVolume(playback.volume + delta, persist: true);
      }
    };

    return PlaybackShortcutActions._(
      next: route((p) => p.nextTrack(), (c) => c.skipNext()),
      previous: route((p) => p.previousTrack(), (c) => c.skipPrevious()),
      volumeUp: volume(_volumeStep),
      volumeDown: volume(-_volumeStep),
      shuffle: route((p) => p.toggleShuffle(), (c) => c.toggleShuffle()),
      repeat: route((p) => p.cycleRepeatMode(), (c) => c.cycleRepeat()),
    );
  }

  static Map<ShortcutActivator, VoidCallback> bindings(BuildContext context) {
    final a = actions(context);
    final settings = AppShortcuts.of(context);
    return {
      for (final (action, callback) in [
        (AppShortcut.next, a.next),
        (AppShortcut.previous, a.previous),
        (AppShortcut.volumeUp, a.volumeUp),
        (AppShortcut.volumeDown, a.volumeDown),
        (AppShortcut.shuffle, a.shuffle),
        (AppShortcut.repeat, a.repeat),
      ])
        ?AppShortcuts.activator(settings, action): callback,
    };
  }
}

/// Set of playback action callbacks (shared by the keyboard mapping / macOS
/// menu bar; built by [PlaybackShortcuts.actions]).
class PlaybackShortcutActions {
  /// Next / previous track.
  final VoidCallback next;

  /// Previous track.
  final VoidCallback previous;

  /// Volume up.
  final VoidCallback volumeUp;

  /// Volume down.
  final VoidCallback volumeDown;

  /// Toggle shuffle.
  final VoidCallback shuffle;

  /// Cycle the repeat mode.
  final VoidCallback repeat;

  const PlaybackShortcutActions._({
    required this.next,
    required this.previous,
    required this.volumeUp,
    required this.volumeDown,
    required this.shuffle,
    required this.repeat,
  });
}
