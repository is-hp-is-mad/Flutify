import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../theme/flutify_tokens.dart';
import '../../screens/player/queue_list.dart';
import '../../widgets/connect/now_playing_source.dart';
import '../../widgets/empty_state.dart';
import '../panel_surface.dart';
import '../shell_layout_controller.dart';
import 'now_playing_details.dart';
import 'panel_lyrics_card.dart';

/// Desktop right panel: the current panel's title + close button at the top,
/// panel content below. There are no tabs: "Now playing" and "Queue" are opened
/// by the player bar's now-playing button and queue button respectively (see
/// [ShellLayoutController]).
///
/// - Now playing: the lyrics card is embedded in the details list; once
///   expanded it fills the whole panel, and collapsing returns to the details;
/// - Queue: the full queue.
///
/// With nothing playing, "Now playing" shows an empty state while "Queue" works
/// as usual.
class NowPlayingPanel extends StatelessWidget {
  const NowPlayingPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final layout = context.watch<ShellLayoutController>();
    // When controlling a remote device, show the remote track (lyrics scroll by
    // the remote position).
    final remote = NowPlayingSource.isRemote(context);
    final track = NowPlayingSource.track(context);
    final l10n = context.l10n;

    final isQueue = layout.panel == RightPanel.queue;
    final expanded = !isQueue && track != null && layout.lyricsExpanded;

    final Widget body;
    if (isQueue) {
      body = const QueueList(horizontalPadding: 16);
    } else if (track == null) {
      body = Center(
        child: EmptyState(
          icon: Icons.music_note_rounded,
          title: l10n.playerNothingPlayingTitle,
          message: l10n.playerNothingPlayingMessage,
        ),
      );
    } else if (expanded) {
      body = Padding(
        // Bottom padding follows the player bar's reserved space so the
        // floating capsule doesn't cover the last line of the expanded lyrics.
        padding: EdgeInsets.fromLTRB(
          12,
          0,
          12,
          12 + MediaQuery.paddingOf(context).bottom,
        ),
        child: PanelLyricsCard(track: track, remote: remote, expanded: true),
      );
    } else {
      body = NowPlayingDetails(track: track, remote: remote);
    }

    return PanelSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PanelHeader(
            title: isQueue ? l10n.queueTitle : l10n.nowPlaying,
            closeTooltip: l10n.shellHidePanel,
            onClose: layout.closeRightPanel,
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: context.motion(const Duration(milliseconds: 320)),
              reverseDuration: context.motion(
                const Duration(milliseconds: 160),
              ),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              // Expanding / collapsing the lyrics: a slight scale-up and fade
              // from the top, so the card appears to grow to fill the panel.
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: ScaleTransition(
                  alignment: Alignment.topCenter,
                  scale: Tween(begin: 0.96, end: 1.0).animate(animation),
                  child: child,
                ),
              ),
              child: KeyedSubtree(
                key: ValueKey((layout.panel, expanded)),
                child: body,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Panel title bar: bold title (cross-fading when the panel changes) + close
/// button on the right.
class _PanelHeader extends StatelessWidget {
  final String title;
  final String closeTooltip;
  final VoidCallback onClose;

  const _PanelHeader({
    required this.title,
    required this.closeTooltip,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 8, 6),
      child: Row(
        children: [
          Expanded(
            child: AnimatedSwitcher(
              duration: context.motion(const Duration(milliseconds: 200)),
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.centerLeft,
                children: [...previous, ?current],
              ),
              child: Text(
                title,
                key: ValueKey(title),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                ),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded, size: 20),
            tooltip: closeTooltip,
            color: theme.colorScheme.onSurfaceVariant,
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}
