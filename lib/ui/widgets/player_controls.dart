import 'package:flutter/material.dart';
import 'package:hyper_glass/hyper_ui.dart' show Pressable;
import 'package:provider/provider.dart';

import '../../l10n/l10n.dart';
import '../../models/playback_state.dart';
import '../../models/track.dart';
import '../../providers/library_provider.dart';
import '../../providers/playback_provider.dart';
import '../../theme/flutify_tokens.dart';
import 'flutify_progress.dart';

// Shared player controls. Each control selects only the state it cares
// about, so e.g. toggling shuffle does not rebuild the play button, cover,
// title and so on.

/// Round play / pause button; shows a spinner while buffering.
class PlayPauseButton extends StatelessWidget {
  final double size;
  final double iconSize;
  final Color background;
  final Color foreground;
  final Duration backgroundAnimationDuration;

  const PlayPauseButton({
    super.key,
    this.size = 60,
    this.iconSize = 34,
    this.background = Colors.white,
    this.foreground = Colors.black,
    this.backgroundAnimationDuration = kThemeChangeDuration,
  });

  @override
  Widget build(BuildContext context) {
    final (isPlaying, isBuffering) = context
        .select<PlaybackProvider, (bool, bool)>(
          (p) => (p.isPlaying, p.isBuffering),
        );
    final tokens = context.tokens;

    final inner = Stack(
      alignment: Alignment.center,
      children: [
        if (isBuffering)
          SizedBox(
            width: size - 8,
            height: size - 8,
            child: FlutifySpinner(
              size: size - 8,
              color: foreground.withAlpha(90),
            ),
          ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          transitionBuilder: (child, anim) =>
              ScaleTransition(scale: anim, child: child),
          child: Icon(
            isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
            key: ValueKey(isPlaying),
            color: foreground,
            size: iconSize,
          ),
        ),
      ],
    );

    if (tokens.hyperMaterial) {
      return SizedBox(
        width: size,
        height: size,
        child: Pressable(
          onTap: () => context.read<PlaybackProvider>().togglePlayPause(),
          child: AnimatedContainer(
            duration: backgroundAnimationDuration,
            decoration: BoxDecoration(
              color: background,
              shape: BoxShape.circle,
            ),
            child: inner,
          ),
        ),
      );
    }

    return SizedBox(
      width: size,
      height: size,
      child: Material(
        color: background,
        animationDuration: backgroundAnimationDuration,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          mouseCursor: SystemMouseCursors.click,
          onTap: () => context.read<PlaybackProvider>().togglePlayPause(),
          child: inner,
        ),
      ),
    );
  }
}

class ShuffleButton extends StatelessWidget {
  final double size;
  final Color inactiveColor;
  final BoxConstraints? constraints;

  const ShuffleButton({
    super.key,
    this.size = 24,
    this.inactiveColor = Colors.white60,
    this.constraints,
  });

  @override
  Widget build(BuildContext context) {
    final shuffle = context.select<PlaybackProvider, bool>((p) => p.shuffle);
    final primary = Theme.of(context).colorScheme.primary;
    return IconButton(
      tooltip: shuffle
          ? context.l10n.playerShuffleOff
          : context.l10n.playerShuffleOn,
      constraints: constraints,
      padding: constraints != null ? EdgeInsets.zero : null,
      icon: _ActiveDot(
        active: shuffle,
        color: primary,
        child: Icon(
          Icons.shuffle_rounded,
          size: size,
          color: shuffle ? primary : inactiveColor,
        ),
      ),
      onPressed: () => context.read<PlaybackProvider>().toggleShuffle(),
    );
  }
}

class RepeatButton extends StatelessWidget {
  final double size;
  final Color inactiveColor;
  final BoxConstraints? constraints;

  const RepeatButton({
    super.key,
    this.size = 24,
    this.inactiveColor = Colors.white60,
    this.constraints,
  });

  @override
  Widget build(BuildContext context) {
    final mode = context.select<PlaybackProvider, SpotifyRepeatMode>(
      (p) => p.repeatMode,
    );
    final primary = Theme.of(context).colorScheme.primary;
    final active = mode != SpotifyRepeatMode.off;
    return IconButton(
      tooltip: switch (mode) {
        SpotifyRepeatMode.off => context.l10n.playerRepeatOn,
        SpotifyRepeatMode.context => context.l10n.playerRepeatOneOn,
        SpotifyRepeatMode.track => context.l10n.playerRepeatOff,
      },
      constraints: constraints,
      padding: constraints != null ? EdgeInsets.zero : null,
      icon: _ActiveDot(
        active: active,
        color: primary,
        child: Icon(
          mode == SpotifyRepeatMode.track
              ? Icons.repeat_one_rounded
              : Icons.repeat_rounded,
          size: size,
          color: active ? primary : inactiveColor,
        ),
      ),
      onPressed: () => context.read<PlaybackProvider>().cycleRepeatMode(),
    );
  }
}

/// Previous / next track.
class SkipButton extends StatelessWidget {
  final bool next;
  final double size;
  final Color color;
  final BoxConstraints? constraints;

  const SkipButton({
    super.key,
    required this.next,
    this.size = 34,
    this.color = Colors.white,
    this.constraints,
  });

  @override
  Widget build(BuildContext context) {
    final playback = context.read<PlaybackProvider>();
    return IconButton(
      tooltip: next ? context.l10n.playerNext : context.l10n.playerPrevious,
      constraints: constraints,
      padding: constraints != null ? EdgeInsets.zero : null,
      icon: Icon(
        next ? Icons.skip_next_rounded : Icons.skip_previous_rounded,
        size: size,
        color: color,
      ),
      onPressed: next ? playback.nextTrack : playback.previousTrack,
    );
  }
}

/// Like button (subscribes to a single track's state in LibraryProvider).
class LikeButton extends StatelessWidget {
  final SpotifyTrack track;
  final double size;
  final Color? inactiveColor;

  const LikeButton({
    super.key,
    required this.track,
    this.size = 24,
    this.inactiveColor,
  });

  @override
  Widget build(BuildContext context) {
    final liked = context.select<LibraryProvider, bool>(
      (l) => l.isLiked(track.id),
    );
    final colorScheme = Theme.of(context).colorScheme;
    final primary = colorScheme.primary;
    final inactive = inactiveColor ?? colorScheme.onSurfaceVariant;
    return IconButton(
      tooltip: liked ? context.l10n.likeRemove : context.l10n.likeAdd,
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        transitionBuilder: (child, anim) =>
            ScaleTransition(scale: anim, child: child),
        child: Icon(
          liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          key: ValueKey(liked),
          size: size,
          color: liked ? primary : inactive,
        ),
      ),
      onPressed: () => context.read<LibraryProvider>().toggleLike(track),
    );
  }
}

/// Spotify style: an active button has a small dot below it.
class _ActiveDot extends StatelessWidget {
  final bool active;
  final Color color;
  final Widget child;

  const _ActiveDot({
    required this.active,
    required this.color,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        child,
        if (active)
          Positioned(
            bottom: -6,
            child: Container(
              width: 4,
              height: 4,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          ),
      ],
    );
  }
}
