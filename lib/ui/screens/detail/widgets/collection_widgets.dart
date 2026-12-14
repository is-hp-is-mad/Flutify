import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/l10n.dart';
import '../../../../models/playback_context.dart';
import '../../../../models/track.dart';
import '../../../../providers/playback_provider.dart';
import '../../../../theme/flutify_tokens.dart';
import '../../../widgets/empty_state.dart';
import '../../../widgets/player_controls.dart';
import '../../../widgets/skeleton.dart';
import '../../auth/login_screen.dart';

// Action row components shared by the playlist / album / artist detail pages
// (for the header, see collection_hero.dart).

/// Large play button on detail pages:
/// this context is playing -> pause; this context is paused -> resume;
/// otherwise play the whole context from the start.
/// When the page takes over playback ([onPlay]) and is waiting for the
/// playlist to refresh ([loading]), shows a spinner.
///
/// As in Spotify, in both dark and light themes it uses an accent background
/// with an automatic black / white icon (the light theme's primary is the
/// darkened variant, so it is not used).
class ContextPlayButton extends StatelessWidget {
  final List<SpotifyTrack> tracks;
  final PlaybackContext playbackContext;
  final double size;

  /// The small button in the pinned title bar needs no shadow.
  final bool elevated;

  /// When non-null, "play from the start" calls this instead (pause /
  /// resume are unchanged), letting the page decide what to play: when the
  /// playlist page's saved sort does not have all tracks yet, it waits for
  /// them to finish fetching, then plays the full list.
  final VoidCallback? onPlay;

  /// Play was tapped and is waiting for the playlist refresh: the icon
  /// becomes a spinner and tapping again does not start a second playback
  /// (what is playing can still be paused / resumed).
  final bool loading;

  const ContextPlayButton({
    super.key,
    required this.tracks,
    required this.playbackContext,
    this.size = 56,
    this.elevated = true,
    this.onPlay,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    final uri = playbackContext.uri;
    final tokens = context.tokens;
    final hyper = tokens.hyperMaterial;
    final scheme = Theme.of(context).colorScheme;
    final (isPlayingThis, isThisContext) = context
        .select<PlaybackProvider, (bool, bool)>(
          (p) => (p.isPlayingContext(uri), p.playbackContext.uri == uri),
        );
    final waiting = loading && !isPlayingThis && !isThisContext;
    final iconColor = hyper ? scheme.onPrimary : tokens.onAccent;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          if (elevated && !hyper)
            BoxShadow(
              color: Colors.black.withAlpha(70),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
        ],
      ),
      child: Material(
        color: hyper ? scheme.primary : tokens.accent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          mouseCursor: tracks.isEmpty
              ? MouseCursor.defer
              : SystemMouseCursors.click,
          onTap: tracks.isEmpty
              ? null
              : () {
                  final playback = context.read<PlaybackProvider>();
                  if (isPlayingThis || isThisContext) {
                    playback.togglePlayPause();
                  } else if (waiting) {
                    return;
                  } else if (onPlay != null) {
                    onPlay!();
                  } else {
                    playback.playContext(tracks, playbackContext);
                  }
                },
          child: waiting
              ? Center(
                  child: SizedBox.square(
                    dimension: size * 0.4,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: iconColor,
                    ),
                  ),
                )
              : Icon(
                  isPlayingThis
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  color: iconColor,
                  size: size * 0.6,
                ),
        ),
      ),
    );
  }
}

/// Action row.
/// - Wide (>= 600, desktop): large play button -> shuffle -> custom buttons
///   (save / more) on the left, tools on the right;
/// - Narrow (phone): custom buttons on the left, shuffle + large play button
///   on the right; tools sit in the gap in the middle of the button row, and
///   when expanded (typing an in-playlist search, see [trailingExpanded])
///   they take a whole row of their own.
class CollectionActionRow extends StatefulWidget {
  final List<Widget> leading;
  final List<SpotifyTrack> tracks;
  final PlaybackContext playbackContext;

  /// Tools (search / sort on the playlist page); compressible, eliding
  /// themselves when space runs short.
  final Widget? trailing;

  /// In the narrow layout the tools are expanded (typing an in-playlist
  /// search): they take a whole row of their own; otherwise they sit on the
  /// left of the button row.
  final bool trailingExpanded;

  /// Button right after the large play button (the discovery feed entry in
  /// the desktop layout, matching the official desktop position); hidden in
  /// the narrow layout.
  final Widget? afterPlay;

  /// Passed to the large play button's [ContextPlayButton.onPlay].
  final VoidCallback? onPlay;

  /// Passed to the large play button's [ContextPlayButton.loading].
  final bool playLoading;

  const CollectionActionRow({
    super.key,
    required this.leading,
    required this.tracks,
    required this.playbackContext,
    this.trailing,
    this.afterPlay,
    this.trailingExpanded = false,
    this.onPlay,
    this.playLoading = false,
  });

  @override
  State<CollectionActionRow> createState() => _CollectionActionRowState();
}

class _CollectionActionRowState extends State<CollectionActionRow> {
  /// The tools hang under a fixed key: when they change slot (button row <->
  /// own row, crossing the 600 breakpoint) their State is preserved (the
  /// input's text / focus / expanded state).
  final _trailingKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final shuffle = ShuffleButton(
      size: 26,
      inactiveColor: colorScheme.onSurfaceVariant,
    );
    final play = ContextPlayButton(
      tracks: widget.tracks,
      playbackContext: widget.playbackContext,
      onPlay: widget.onPlay,
      loading: widget.playLoading,
    );
    final trailing = widget.trailing == null
        ? null
        : KeyedSubtree(key: _trailingKey, child: widget.trailing!);
    final afterPlay = widget.afterPlay;
    final leading = widget.leading;

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 600) {
          return Row(
            children: [
              play,
              if (afterPlay != null) ...[const SizedBox(width: 14), afterPlay],
              const SizedBox(width: 20),
              shuffle,
              const SizedBox(width: 4),
              ...leading,
              const SizedBox(width: 16),
              // Fill the remaining width and align right: the input inside
              // the tools needs a bounded width
              Expanded(
                child: Align(alignment: Alignment.centerRight, child: trailing),
              ),
            ],
          );
        }
        // Narrow (phone portrait): the collapsed tools (search icon + sort
        // button) share a row with the custom buttons, shuffle, and play
        // button, placed in the gap between the buttons and vertically
        // centered with the play button
        if (trailing == null || !widget.trailingExpanded) {
          return Row(
            children: [
              ...leading,
              if (trailing != null)
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: trailing,
                  ),
                )
              else
                const Spacer(),
              const SizedBox(width: 8),
              shuffle,
              const SizedBox(width: 8),
              play,
            ],
          );
        }
        // Tools expanded (typing an in-playlist search): the input takes its
        // own full-width row. Squeezed into the button row it would get only
        // a few dozen pixels (not even room for the prefix / suffix icons)
        // and be impossible to tap into
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ...leading,
                const Spacer(),
                shuffle,
                const SizedBox(width: 8),
                play,
              ],
            ),
            const SizedBox(height: 8),
            Align(alignment: Alignment.centerLeft, child: trailing),
          ],
        );
      },
    );
  }
}

/// Save button (the outlined heart shared by playlists / albums / podcasts).
class SaveToggleButton extends StatelessWidget {
  final bool saved;
  final VoidCallback onPressed;

  const SaveToggleButton({
    super.key,
    required this.saved,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return IconButton(
      tooltip: saved ? context.l10n.libraryRemove : context.l10n.libraryAdd,
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        transitionBuilder: (child, anim) =>
            ScaleTransition(scale: anim, child: child),
        child: Icon(
          saved ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          key: ValueKey(saved),
          size: 28,
          color: saved ? primary : null,
        ),
      ),
      onPressed: onPressed,
    );
  }
}

/// Placeholder for an empty / loading list (Sliver).
///
/// While loading it shows skeleton rows as tall as a TrackTile, so the list
/// does not jump when loading completes.
class CollectionPlaceholder extends StatelessWidget {
  final bool loading;
  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  const CollectionPlaceholder({
    super.key,
    this.loading = false,
    this.message = '',
    this.icon = Icons.queue_music_rounded,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return SliverToBoxAdapter(
        child: SkeletonPulse(
          child: Column(
            children: [for (var i = 0; i < 6; i++) const _SkeletonTrackRow()],
          ),
        ),
      );
    }
    return SliverToBoxAdapter(
      child: Center(
        child: EmptyState(
          icon: icon,
          title: message,
          compact: true,
          actionLabel: actionLabel,
          onAction: onAction,
        ),
      ),
    );
  }
}

/// Placeholder when a detail page cannot get data (Sliver):
/// - Not signed in: explains that sign-in is needed; the button opens the
///   sign-in page and calls [onRetry] to reload after a successful sign-in;
/// - Other failures: suggests checking the network; the button calls
///   [onRetry] directly.
class CollectionErrorPlaceholder extends StatelessWidget {
  final bool signedOut;
  final VoidCallback onRetry;

  const CollectionErrorPlaceholder({
    super.key,
    required this.signedOut,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (signedOut) {
      return CollectionPlaceholder(
        message: l10n.detailSignInRequired,
        icon: Icons.lock_outline_rounded,
        actionLabel: l10n.shellSignIn,
        onAction: () async {
          if (await LoginScreen.open(context) && context.mounted) onRetry();
        },
      );
    }
    return CollectionPlaceholder(
      message: l10n.detailLoadFailed,
      icon: Icons.cloud_off_rounded,
      actionLabel: l10n.commonRetry,
      onAction: onRetry,
    );
  }
}

class _SkeletonTrackRow extends StatelessWidget {
  const _SkeletonTrackRow();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          SkeletonBox(
            width: 48,
            height: 48,
            borderRadius: BorderRadius.all(Radius.circular(6)),
          ),
          SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FractionallySizedBox(
                  widthFactor: 0.6,
                  alignment: Alignment.centerLeft,
                  child: SkeletonBox(height: 13),
                ),
                SizedBox(height: 8),
                FractionallySizedBox(
                  widthFactor: 0.35,
                  alignment: Alignment.centerLeft,
                  child: SkeletonBox(height: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
