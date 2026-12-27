import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/platform/flutify_platform.dart';
import '../../core/utils/artwork_palette.dart';
import '../../l10n/l10n.dart';
import '../../models/track.dart';
import '../../providers/connect_provider.dart';
import '../../providers/playback_provider.dart';
import '../../theme/flutify_tokens.dart';
import '../screens/player/device_picker_sheet.dart';
import '../screens/player/full_player_sheet.dart';
import '../screens/player/player_expansion.dart';
import 'connect/connect_actions.dart';
import 'connect/remote_mini_player.dart';
import 'cover_image.dart';
import 'marquee_text.dart';
import 'mini_player_frame.dart';
import 'playback_scrubber.dart';
import 'player_controls.dart';

/// Floating capsule mini player on mobile (above the frosted-glass bottom
/// navigation).
///
/// - Capsule shaped, with a background color taken from the album cover and
///   darkened (as in Spotify), transitioning smoothly on track change;
/// - A 2px thin progress line inset at the bottom;
/// - Swipe left / right for previous / next track; tap to expand the
///   full-screen player;
/// - Rebuilds only on track change; the progress line and play button each
///   subscribe locally.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    // Switch to the remote capsule while controlling another device
    if (ConnectActions.showRemote(context)) return const RemoteMiniPlayer();
    final track = context.select<PlaybackProvider, SpotifyTrack?>(
      (p) => p.currentTrack,
    );
    // T1.2 appear/disappear: size grow/shrink (AnimatedSize) + slide in /
    // fade out (AnimatedSwitcher).
    // Apple feel: ~0.5s slide in, almost no overshoot (near critical
    // damping).
    // Reduce Motion / animations disabled: a zero-duration animation swaps the
    // child instantly during layout (RenderAnimatedSize mutated in its own
    // performLayout), so bypass it entirely.
    final appearDuration = context.motion(const Duration(milliseconds: 420));
    final fadeDuration = context.motion(const Duration(milliseconds: 380));
    if (appearDuration <= Duration.zero || fadeDuration <= Duration.zero) {
      return track == null
          ? const SizedBox.shrink()
          : _buildPill(context, track);
    }
    return AnimatedSize(
      duration: appearDuration,
      curve: PlayerExpansionMotion.curve,
      alignment: Alignment.bottomCenter,
      child: AnimatedSwitcher(
        duration: fadeDuration,
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.4),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
        layoutBuilder: (currentChild, previousChildren) => Stack(
          alignment: Alignment.bottomCenter,
          clipBehavior: Clip.none,
          children: [...previousChildren, ?currentChild],
        ),
        child: track == null
            ? const SizedBox(
                width: double.infinity,
                key: ValueKey('mini-player-empty'),
              )
            : KeyedSubtree(
                key: const ValueKey('mini-player-pill'),
                child: _buildPill(context, track),
              ),
      ),
    );
  }

  Widget _buildPill(BuildContext context, SpotifyTrack track) {
    // In the square style the capsule becomes a 16px rounded rectangle; other
    // styles keep the capsule
    final tokens = context.tokens;
    final ShapeBorder shape = tokens.squareCorners
        ? RoundedRectangleBorder(borderRadius: tokens.radius(16))
        : const StadiumBorder();

    return ArtworkColorBuilder(
      imageUrl: track.coverUrl,
      // Foreground is always white; before color extraction / without a cover,
      // fall back to a dark graphite (inverseSurface is light in dark themes)
      fallback: const Color(0xFF3A3A42),
      builder: (context, artColor) {
        final background = Color.lerp(artColor, Colors.black, 0.35)!;
        return MiniPlayerBounds(
          child: PlayerExpansionSource(
            key: const ValueKey('mini-player-expansion-source'),
            color: background,
            translucent: tokens.translucentBar,
            borderRadius: MiniPlayerStyle.surfaceRadius(context),
            // Two copies inside the expanding shell (without the cover, which
            // flies separately): white text on the cover color, and the
            // as-is version on glass
            compactChild: MiniPlayerDock.carry(
              context,
              _MiniPlayerFace(
                track: track,
                showArtwork: false,
                onSurface: false,
              ),
            ),
            material: MiniPlayerStyle.expansionMaterial(
              context,
              MiniPlayerDock.carry(
                context,
                _MiniPlayerFace(track: track, showArtwork: false),
              ),
            ),
            child: MiniPlayerSurface(
              background: background,
              shape: shape,
              child: Material(
                type: MaterialType.transparency,
                // Swipe up to open the player screen following the finger
                // (Apple Music mini bar behavior); horizontal swipe changes
                // track and tap works as before
                child: PlayerOpenDrag(
                  child: InkWell(
                    customBorder: shape,
                    mouseCursor: SystemMouseCursors.click,
                    onTap: () => FullPlayerSheet.show(context),
                    child: MiniPlayerSwipe(
                      onSwipe: (next) {
                        final playback = context.read<PlaybackProvider>();
                        next
                            ? playback.nextTrack()
                            : playback.previousTrack(allowRestart: false);
                      },
                      child: _MiniPlayerFace(track: track),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Everything drawn on the mini bar: the row + the thin progress line at the
/// bottom.
///
/// The expanding shell uses a copy without the cover ([showArtwork] is
/// false), with the same layout as the real one, so it lines up pixel for
/// pixel when the shell lands back on the mini bar; when [onSurface] is
/// false it is drawn on the cover color (white text).
class _MiniPlayerFace extends StatelessWidget {
  final SpotifyTrack track;
  final bool showArtwork;
  final bool onSurface;

  const _MiniPlayerFace({
    required this.track,
    this.showArtwork = true,
    this.onSurface = true,
  });

  @override
  Widget build(BuildContext context) {
    final foreground = MiniPlayerStyle.foreground(
      context,
      onSurface: onSurface,
    );
    return Stack(
      children: [
        _MiniPlayerRow(
          track: track,
          showArtwork: showArtwork,
          onSurface: onSurface,
        ),
        // Thin progress line: inset into the capsule's straight segment,
        // clear of the rounded ends
        Positioned(
          left: 28,
          right: 28,
          bottom: 3,
          child: MiniPlayerFoldAway(
            fold: MiniPlayerDock.maybeOf(context),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(1),
              child: PlaybackProgressLine(
                height: 2,
                color: foreground,
                backgroundColor: foreground.withAlpha(40),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MiniPlayerRow extends StatelessWidget {
  final SpotifyTrack track;
  final bool showArtwork;
  final bool onSurface;

  const _MiniPlayerRow({
    required this.track,
    this.showArtwork = true,
    this.onSurface = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    // With a remote session (paused), highlight the device button as a hint
    // that playback can be moved back
    final activeDeviceName = context.select<ConnectProvider?, String?>(
      (c) => (c?.hasRemoteSession ?? false) ? c?.activeDevice?.name : null,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        // Keep the iOS device shortcut while expanded. Test the resting
        // width so it fades with the heart instead of jumping mid-fold.
        final dock = MiniPlayerDock.maybeOf(context);
        final showDevice = dock == null
            ? width >= 340
            : FlutifyPlatform.isIOS && MediaQuery.sizeOf(context).width >= 372;
        final showLike = dock != null || width >= 260;
        final artwork = MiniPlayerStyle.artworkSize(context);
        final foreground = MiniPlayerStyle.foreground(
          context,
          onSurface: onSurface,
        );
        final secondary = MiniPlayerStyle.secondary(
          context,
          onSurface: onSurface,
        );

        return Padding(
          padding: MiniPlayerStyle.rowPadding(context),
          child: Row(
            children: [
              if (showArtwork)
                PlayerArtworkHero(
                  imageUrl: track.coverUrl,
                  child: CoverImage(
                    url: track.coverUrl,
                    size: artwork,
                    circular: true,
                  ),
                )
              else
                SizedBox(width: artwork, height: artwork),
              const SizedBox(width: 12),

              // Track title / artist (or the current Connect device)
              // The capsule height is fixed, and two lines of text would
              // overflow it when the system font is enlarged; cap the text
              // scale at 1.15x here
              Expanded(
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.15,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: Column(
                      key: ValueKey(track.id),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        MarqueeText(
                          key: PlayerExpansionSource.titleKey(
                            context,
                            track.id,
                          ),
                          text: track.name,
                          edgeFadeInset: 4,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: foreground,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          track.artistNames,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: secondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              if (showDevice)
                MiniPlayerFoldAway(
                  fold: dock,
                  collapse: true,
                  child: IconButton(
                    tooltip:
                        activeDeviceName ?? context.l10n.deviceConnectTitle,
                    icon: Icon(
                      Icons.devices_rounded,
                      color: activeDeviceName != null
                          ? colorScheme.primary
                          : secondary,
                      size: 20,
                    ),
                    onPressed: () => DevicePickerSheet.show(context),
                  ),
                ),

              if (showLike)
                MiniPlayerFoldAway(
                  fold: dock,
                  collapse: true,
                  child: LikeButton(
                    track: track,
                    size: 22,
                    inactiveColor: secondary,
                  ),
                ),

              PlayPauseButton(
                size: 40,
                iconSize: 26,
                background: Colors.transparent,
                foreground: foreground,
              ),
            ],
          ),
        );
      },
    );
  }
}
