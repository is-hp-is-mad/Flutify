import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../models/shortcut_settings.dart';
import '../../widgets/keyboard_shortcuts.dart';

/// Handles playback shortcuts inside the discovery feed (previous / next /
/// play-pause → mute) and hardware media keys.
KeyEventResult handleWatchFeedMediaKey(
  BuildContext context,
  KeyEvent event, {
  required VoidCallback onPrevious,
  required VoidCallback onNext,
  required VoidCallback onToggleMute,
}) {
  if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
    return KeyEventResult.ignored;
  }
  final key = event.logicalKey;
  final shortcuts = AppShortcuts.of(context);
  final nextCombo = AppShortcuts.comboOf(shortcuts, AppShortcut.next);
  if ((nextCombo != null && AppShortcuts.matches(nextCombo, event)) ||
      key == LogicalKeyboardKey.mediaTrackNext) {
    onNext();
    return KeyEventResult.handled;
  }
  final prevCombo = AppShortcuts.comboOf(shortcuts, AppShortcut.previous);
  if ((prevCombo != null && AppShortcuts.matches(prevCombo, event)) ||
      key == LogicalKeyboardKey.mediaTrackPrevious) {
    onPrevious();
    return KeyEventResult.handled;
  }
  final playPauseCombo = AppShortcuts.comboOf(shortcuts, AppShortcut.playPause);
  if ((playPauseCombo != null && AppShortcuts.matches(playPauseCombo, event)) ||
      key == LogicalKeyboardKey.mediaPlayPause ||
      key == LogicalKeyboardKey.mediaPlay ||
      key == LogicalKeyboardKey.mediaPause ||
      key == LogicalKeyboardKey.audioVolumeMute) {
    if (event is KeyDownEvent) {
      onToggleMute();
    }
    return KeyEventResult.handled;
  }
  return KeyEventResult.ignored;
}
