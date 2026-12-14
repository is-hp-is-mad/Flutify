import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../screens/player/lyrics_sheet.dart';
import '../shell/shell_layout_controller.dart';

/// The player bar's "playback status" button (shared by the local and remote
/// player bars).
///
/// In the three-column layout it toggles the right panel's "Now Playing /
/// Lyrics" (the two switch at the top of the right panel) and is highlighted
/// while the right panel shows them; without a layout ([layout] is null, the
/// player bar used on its own) it opens the bottom lyrics panel.
class PlaybackStatusButton extends StatelessWidget {
  final ShellLayoutController? layout;
  final ButtonStyle? style;

  const PlaybackStatusButton({super.key, required this.layout, this.style});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final layout = this.layout;
    final active = layout?.playbackStatusVisible ?? false;
    return IconButton(
      icon: Icon(
        active ? Icons.view_sidebar_rounded : Icons.view_sidebar_outlined,
        size: 20,
      ),
      color: active ? colorScheme.primary : colorScheme.onSurfaceVariant,
      tooltip: context.l10n.shellPlaybackStatus,
      style: style,
      onPressed: layout == null
          ? () => LyricsSheet.show(context)
          : layout.togglePlaybackStatus,
    );
  }
}
