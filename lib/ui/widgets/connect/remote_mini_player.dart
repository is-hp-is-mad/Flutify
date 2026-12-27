import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/utils/artwork_palette.dart';
import '../../../l10n/l10n.dart';
import '../../../providers/connect_provider.dart';
import '../../../theme/flutify_tokens.dart';
import '../../screens/player/device_picker_sheet.dart';
import '../../screens/player/full_player_sheet.dart';
import '../../screens/player/player_expansion.dart';
import '../cover_image.dart';
import '../marquee_text.dart';
import '../mini_player_frame.dart';
import 'connect_actions.dart';
import 'connect_device_icon.dart';
import 'remote_progress.dart';

/// Remote mode of the mobile mini player: looks the same as the local capsule,
/// but its content and buttons act on the remote device.
///
/// - The second line becomes accent-colored "Playing on {device}" (as in the
///   official mobile app);
/// - Tapping opens the full-screen player (remote track, remote position and
///   remote controls behave as in local mode); the device button opens the
///   device panel; swiping left/right changes track;
/// - The thin progress line at the bottom is extrapolated from the server
///   snapshot.
class RemoteMiniPlayer extends StatelessWidget {
  const RemoteMiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final connect = context.watch<ConnectProvider>();
    final player = connect.player;
    final track = connect.remoteTrack;
    final imageUrl = track?.coverUrl ?? player.imageUrl;

    final tokens = context.tokens;
    final ShapeBorder shape = tokens.squareCorners
        ? RoundedRectangleBorder(borderRadius: tokens.radius(16))
        : const StadiumBorder();

    return ArtworkColorBuilder(
      imageUrl: imageUrl,
      fallback: const Color(0xFF3A3A42),
      builder: (context, artColor) {
        final background = Color.lerp(artColor, Colors.black, 0.35)!;
        final title = track?.name ?? player.title;
        _RemoteMiniFace face({required bool onSurface}) => _RemoteMiniFace(
          imageUrl: imageUrl,
          title: title,
          trackKey: player.trackUri,
          showArtwork: false,
          onSurface: onSurface,
        );
        return MiniPlayerBounds(
          child: PlayerExpansionSource(
            key: const ValueKey('mini-player-expansion-source'),
            color: background,
            translucent: tokens.translucentBar,
            borderRadius: MiniPlayerStyle.surfaceRadius(context),
            // Two copies inside the expanding shell (without the cover): white
            // text on the cover color, and the plain one on glass.
            compactChild: MiniPlayerDock.carry(context, face(onSurface: false)),
            material: MiniPlayerStyle.expansionMaterial(
              context,
              MiniPlayerDock.carry(context, face(onSurface: true)),
            ),
            child: MiniPlayerSurface(
              background: background,
              shape: shape,
              child: Material(
                type: MaterialType.transparency,
                // Swipe up to open the player screen following the finger
                // (Apple Music mini bar behavior); horizontal swipes change
                // track and tapping works as before.
                child: PlayerOpenDrag(
                  child: InkWell(
                    customBorder: shape,
                    mouseCursor: SystemMouseCursors.click,
                    onTap: () => FullPlayerSheet.show(context),
                    child: MiniPlayerSwipe(
                      onSwipe: (next) => ConnectActions.run(
                        context,
                        next ? connect.skipNext : connect.skipPrevious,
                      ),
                      child: _RemoteMiniFace(
                        imageUrl: imageUrl,
                        title: title,
                        trackKey: player.trackUri,
                      ),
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

/// Everything drawn on the remote mini bar: the row + the thin progress line at
/// the bottom (the expanding shell uses a copy without the cover).
class _RemoteMiniFace extends StatelessWidget {
  final String imageUrl;
  final String title;
  final String trackKey;
  final bool showArtwork;
  final bool onSurface;

  const _RemoteMiniFace({
    required this.imageUrl,
    required this.title,
    required this.trackKey,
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
        _RemoteMiniRow(
          imageUrl: imageUrl,
          title: title,
          trackKey: trackKey,
          showArtwork: showArtwork,
          onSurface: onSurface,
        ),
        // Thin progress line: inset left and right to stay within the capsule's
        // straight section.
        Positioned(
          left: 28,
          right: 28,
          bottom: 3,
          child: MiniPlayerFoldAway(
            fold: MiniPlayerDock.maybeOf(context),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(1),
              child: RemoteProgressBuilder(
                builder: (context, positionMs, durationMs) =>
                    LinearProgressIndicator(
                      value: durationMs <= 0
                          ? 0
                          : (positionMs / durationMs).clamp(0.0, 1.0),
                      minHeight: 2,
                      backgroundColor: foreground.withAlpha(40),
                      valueColor: AlwaysStoppedAnimation<Color>(foreground),
                    ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _RemoteMiniRow extends StatelessWidget {
  final String imageUrl;
  final String title;
  final String trackKey;
  final bool showArtwork;
  final bool onSurface;

  const _RemoteMiniRow({
    required this.imageUrl,
    required this.title,
    required this.trackKey,
    this.showArtwork = true,
    this.onSurface = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final connect = context.watch<ConnectProvider>();
    final device = connect.activeDevice;
    final playing = connect.player.isAudible;

    final artwork = MiniPlayerStyle.artworkSize(context);
    final foreground = MiniPlayerStyle.foreground(
      context,
      onSurface: onSurface,
    );

    return Padding(
      padding: MiniPlayerStyle.rowPadding(context),
      child: Row(
        children: [
          if (showArtwork)
            PlayerArtworkHero(
              imageUrl: imageUrl,
              child: CoverImage(url: imageUrl, size: artwork, circular: true),
            )
          else
            SizedBox(width: artwork, height: artwork),
          const SizedBox(width: 12),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: Column(
                key: ValueKey(trackKey),
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  MarqueeText(
                    key: PlayerExpansionSource.titleKey(context, trackKey),
                    text: title,
                    edgeFadeInset: 4,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: foreground,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Icon(
                        device == null
                            ? Icons.devices_rounded
                            : connectDeviceIcon(device.type),
                        size: 13,
                        color: tokens.accent,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          context.l10n.connectPlayingOn(device?.name ?? ''),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: tokens.accent,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          // When the Android floating bar collapses, give its width to the
          // track title.
          MiniPlayerFoldAway(
            fold: MiniPlayerDock.maybeOf(context),
            collapse: true,
            child: IconButton(
              tooltip: context.l10n.deviceConnectTitle,
              icon: Icon(Icons.devices_rounded, color: tokens.accent, size: 20),
              onPressed: () => DevicePickerSheet.show(context),
            ),
          ),
          SizedBox.square(
            dimension: 40,
            child: IconButton(
              padding: EdgeInsets.zero,
              tooltip: context.l10n.shortcutPlayPause,
              icon: Icon(
                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                size: 26,
                color: foreground,
              ),
              onPressed: () =>
                  ConnectActions.run(context, connect.togglePlayPause),
            ),
          ),
        ],
      ),
    );
  }
}
