import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/l10n.dart';
import '../../models/track.dart';
import '../../providers/connect_provider.dart';
import '../../providers/playback_provider.dart';
import '../../theme/flutify_tokens.dart';
import '../navigation/app_routes.dart';
import '../screens/player/device_picker_sheet.dart';
import '../screens/player/full_player_sheet.dart';
import '../screens/player/immersive_lyrics_screen.dart';
import '../screens/player/queue_sheet.dart';
import '../shell/shell_layout_controller.dart';
import 'artist_links.dart';
import 'connect/connect_actions.dart';
import 'connect/remote_player_bar.dart';
import 'liquid_glass.dart';
import 'marquee_text.dart';
import 'playback_scrubber.dart';
import 'playback_status_button.dart';
import 'player_bar_cover.dart';
import 'player_controls.dart';
import 'sleep_timer/sleep_timer_indicator.dart';

/// Desktop floating bottom player: a floating capsule in iOS liquid-glass
/// style.
///
/// Use with `Scaffold(extendBody: true)`: the three columns extend to the
/// bottom of the window and the capsule shows the content behind it through the
/// blur. The total reserved height ([reservedHeight]) reaches pages via
/// MediaQuery's bottom padding (see ContentBottomSpacer).
///
/// This widget only rebuilds on track changes; the controls, progress bar and
/// volume each subscribe locally.
class DesktopPlayerBar extends StatelessWidget {
  const DesktopPlayerBar({super.key});

  /// Glass capsule height and surrounding margins; total reserved = capsule +
  /// top gap + bottom margin.
  static const double capsuleHeight = 90;
  static const double marginTop = 6;
  static const double marginBottom = 12;
  static const double marginSide = 16;
  static const double reservedHeight = capsuleHeight + marginTop + marginBottom;

  @override
  Widget build(BuildContext context) {
    // While controlling another device, swap the whole bar for the remote
    // player bar.
    if (ConnectActions.showRemote(context)) return const RemotePlayerBar();
    final colorScheme = Theme.of(context).colorScheme;
    final track = context.select<PlaybackProvider, SpotifyTrack?>(
      (p) => p.currentTrack,
    );

    // With no track, keep the same floating capsule with a placeholder so the
    // content area height doesn't jump.
    if (track == null) {
      return const PlayerBarGlassCapsule(child: _IdleBar());
    }

    return PlayerBarGlassCapsule(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final totalWidth = constraints.maxWidth;
          final sideWidth = (totalWidth * 0.28).clamp(160.0, 300.0);

          return Row(
            children: [
              SizedBox(
                width: sideWidth,
                child: _NowPlayingInfo(track: track),
              ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 620),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ShuffleButton(
                              size: 18,
                              inactiveColor: colorScheme.onSurfaceVariant,
                              constraints: _small,
                            ),
                            const SizedBox(width: 8),
                            SkipButton(
                              next: false,
                              size: 22,
                              color: colorScheme.onSurface,
                              constraints: _small,
                            ),
                            const SizedBox(width: 10),
                            // Dark: white background, black icon; light: black
                            // background, white icon.
                            PlayPauseButton(
                              size: 36,
                              iconSize: 22,
                              background: colorScheme.onSurface,
                              foreground: colorScheme.surface,
                            ),
                            const SizedBox(width: 10),
                            SkipButton(
                              next: true,
                              size: 22,
                              color: colorScheme.onSurface,
                              constraints: _small,
                            ),
                            const SizedBox(width: 8),
                            RepeatButton(
                              size: 18,
                              inactiveColor: colorScheme.onSurfaceVariant,
                              constraints: _small,
                            ),
                          ],
                        ),
                        const PlaybackScrubber(compact: true),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(width: sideWidth, child: const _RightControls()),
            ],
          );
        },
      ),
    );
  }

  static const BoxConstraints _small = BoxConstraints(
    minWidth: 32,
    minHeight: 32,
  );
}

/// The floating liquid-glass capsule of the desktop player bar (shared by the
/// local and remote player bars).
///
/// Three layers: a soft shadow (lift) → background blur + saturation boost
/// ([LiquidGlass]) → a very faint surface color fill (keeps text readable over
/// busy content). Blur and opacity follow the "Liquid glass" settings.
/// [attachment] (e.g. the Connect "Playing on X" strip) wraps the capsule's
/// bottom: as wide as the capsule, with its two top corners curling up along
/// the capsule's bottom corner arcs (see AttachedStripShape).
class PlayerBarGlassCapsule extends StatelessWidget {
  final Widget child;

  /// Attachment wrapping the bottom of the capsule ([AttachedStripShape]); when
  /// null the capsule is only its main body height. Attachment height =
  /// [attachmentVisibleHeight] + capsule corner radius (the curled-up part
  /// overlaps the capsule).
  final Widget? attachment;

  /// Height of the attachment visible below the capsule's bottom edge.
  final double attachmentVisibleHeight;

  const PlayerBarGlassCapsule({
    super.key,
    required this.child,
    this.attachment,
    this.attachmentVisibleHeight = 0,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = colorScheme.brightness == Brightness.dark;
    final tokens = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        DesktopPlayerBar.marginSide,
        DesktopPlayerBar.marginTop,
        DesktopPlayerBar.marginSide,
        DesktopPlayerBar.marginBottom,
      ),
      child: Builder(
        builder: (context) {
          final translucent = tokens.translucentBar;
          final corner = tokens.corner(28);
          // On translucent bars, drop the solid outer black shadow and use
          // HyperBlendSurface's own ViewShadow(hollow: true) instead, so the
          // BackdropFilter doesn't blur the pure black shadow into the glass
          // and make it look grey and dirty.
          final shadow = translucent
              ? null
              : BoxDecoration(
                  borderRadius: tokens.radius(28),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withAlpha(isDark ? 70 : 36),
                      blurRadius: 28,
                      offset: const Offset(0, 10),
                    ),
                  ],
                );
          final barContent = SizedBox(
            height: DesktopPlayerBar.capsuleHeight,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: child,
            ),
          );
          // On translucent bars, drop the extra dark background layer to
          // restore the clean translucency and the crisp diffuse hairline
          // border.
          final glassChild = translucent
              ? barContent
              : ColoredBox(
                  color: colorScheme.surfaceContainerLowest.withAlpha(
                    isDark ? 72 : 104,
                  ),
                  child: barContent,
                );
          final glass = LiquidGlass(
            borderRadius: tokens.radius(28),
            child: glassChild,
          );
          if (attachment == null) {
            return shadow == null
                ? glass
                : DecoratedBox(decoration: shadow, child: glass);
          }
          // The attachment is as wide as the capsule; its curled-up part (one
          // corner radius high) sits over the capsule's bottom corners and the
          // visible part takes the bottom. The shadow wraps the whole "capsule
          // + base" combination so the capsule's own shadow doesn't fall on the
          // seam.
          final body = Stack(
            children: [
              Padding(
                padding: EdgeInsets.only(bottom: attachmentVisibleHeight),
                child: glass,
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: attachmentVisibleHeight + corner,
                child: attachment!,
              ),
            ],
          );
          return shadow == null
              ? body
              : DecoratedBox(decoration: shadow, child: body);
        },
      ),
    );
  }
}

/// Shape of the strip wrapping the capsule's bottom: as wide as the capsule,
/// its two top corners curl up along the capsule's bottom corner arcs, and its
/// two bottom corners have the same radius as the capsule, like a base fitted
/// around the bottom of the capsule.
///
/// Strip height = visible height + [cornerRadius] (the curled-up part overlaps
/// the capsule); content should go in the visible area at the bottom (see
/// RemotePlayingStrip).
class AttachedStripShape extends OutlinedBorder {
  /// The capsule's corner radius (both the curl-up arc and the bottom corners
  /// match it).
  final double cornerRadius;

  const AttachedStripShape({required this.cornerRadius});

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    const pi = 3.141592653589793;
    final c = cornerRadius;
    return Path()
      // Top left: from the top-left tip, curl down along the capsule's bottom
      // corner arc to (left+c, top+c).
      ..moveTo(rect.left, rect.top)
      ..arcTo(
        Rect.fromCircle(center: Offset(rect.left + c, rect.top), radius: c),
        pi,
        -pi / 2,
        false,
      )
      // Middle top edge: flush against the capsule's bottom edge.
      ..lineTo(rect.right - c, rect.top + c)
      // Top right: curl up along the capsule's bottom corner arc to the
      // top-right tip.
      ..arcTo(
        Rect.fromCircle(center: Offset(rect.right - c, rect.top), radius: c),
        pi / 2,
        -pi / 2,
        false,
      )
      ..lineTo(rect.right, rect.bottom - c)
      // Bottom-right outer corner.
      ..arcTo(
        Rect.fromCircle(
          center: Offset(rect.right - c, rect.bottom - c),
          radius: c,
        ),
        0,
        pi / 2,
        false,
      )
      ..lineTo(rect.left + c, rect.bottom)
      // Bottom-left outer corner.
      ..arcTo(
        Rect.fromCircle(
          center: Offset(rect.left + c, rect.bottom - c),
          radius: c,
        ),
        pi / 2,
        pi / 2,
        false,
      )
      ..close();
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  OutlinedBorder copyWith({BorderSide? side}) => this;

  @override
  ShapeBorder scale(double t) => this;
}

/// Idle state: grey cover placeholder + hint text + disabled play button.
class _IdleBar extends StatelessWidget {
  const _IdleBar();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            Icons.music_note_rounded,
            color: colorScheme.onSurfaceVariant.withAlpha(140),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            context.l10n.playerIdleHint,
            style: TextStyle(
              color: colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Icon(
          Icons.play_circle_fill_rounded,
          size: 40,
          color: colorScheme.onSurfaceVariant.withAlpha(80),
        ),
        const Spacer(),
      ],
    );
  }
}

class _NowPlayingInfo extends StatelessWidget {
  final SpotifyTrack track;

  const _NowPlayingInfo({required this.track});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Row(
      children: [
        PlayerBarCover(
          url: track.coverUrl,
          layout: context.watch<ShellLayoutController?>(),
          onOpenFallback: () => FullPlayerSheet.show(context),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _HoverLink(
                text: track.name,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
                marquee: true,
                onTap: track.album == null
                    ? null
                    : () => AppRoutes.openAlbum(context, track.album!),
              ),
              const SizedBox(height: 2),
              // With multiple artists, each name is tappable and underlined on
              // hover on its own (#113).
              ArtistLinks(
                artists: track.artists,
                hoverUnderline: true,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        LikeButton(
          track: track,
          size: 20,
          inactiveColor: colorScheme.onSurfaceVariant,
        ),
      ],
    );
  }
}

/// Text link underlined on hover (desktop interaction convention).
class _HoverLink extends StatefulWidget {
  final String text;
  final TextStyle? style;
  final bool marquee;
  final VoidCallback? onTap;

  const _HoverLink({
    required this.text,
    this.style,
    this.marquee = false,
    this.onTap,
  });

  @override
  State<_HoverLink> createState() => _HoverLinkState();
}

class _HoverLinkState extends State<_HoverLink> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : MouseCursor.defer,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: widget.marquee
            ? MarqueeText(
                text: widget.text,
                style: widget.style?.copyWith(
                  decoration: _hover && widget.onTap != null
                      ? TextDecoration.underline
                      : null,
                ),
              )
            : Text(
                widget.text,
                style: widget.style?.copyWith(
                  decoration: _hover && widget.onTap != null
                      ? TextDecoration.underline
                      : null,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
      ),
    );
  }
}

/// Style for the 32px small icon buttons on the right of the player bar.
///
/// M3's IconButton pads the tap target to 48px by default and `constraints`
/// can't shrink it, so tighten it explicitly here; otherwise 5 buttons + the
/// volume slider don't fit in 300px.
final ButtonStyle _barIconStyle = IconButton.styleFrom(
  fixedSize: const Size.square(_RightControls.buttonSize),
  minimumSize: const Size.square(_RightControls.buttonSize),
  padding: EdgeInsets.zero,
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
);

class _RightControls extends StatelessWidget {
  const _RightControls();

  static const double buttonSize = 32;
  static const double _sliderWidth = 92;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Highlight the device button when a remote device has a session (paused),
    // as a hint that playback can be moved back.
    final hasDevice = context.select<ConnectProvider?, bool>(
      (c) => c?.hasRemoteSession ?? false,
    );
    // Within the three-column shell: the now-playing button toggles the right
    // panel's "Now playing" view (with lyrics), and the queue button toggles
    // the separate "Queue" panel. Without the shell (player bar used on its
    // own) it falls back to the bottom sheet.
    final layout = context.watch<ShellLayoutController?>();

    final buttons = <Widget>[
      if (SleepTimerIndicator.isActive(context))
        SleepTimerIndicator(style: _barIconStyle),
      PlaybackStatusButton(layout: layout, style: _barIconStyle),
      IconButton(
        icon: const Icon(Icons.queue_music_rounded, size: 20),
        color: layout?.isShowing(RightPanel.queue) ?? false
            ? colorScheme.primary
            : colorScheme.onSurfaceVariant,
        tooltip: context.l10n.queueTitle,
        style: _barIconStyle,
        onPressed: layout == null
            ? () => QueueSheet.show(context)
            : () => layout.togglePanel(RightPanel.queue),
      ),
      IconButton(
        icon: Icon(
          Icons.devices_rounded,
          size: 20,
          color: hasDevice ? colorScheme.primary : colorScheme.onSurfaceVariant,
        ),
        tooltip: context.l10n.deviceConnectTitle,
        style: _barIconStyle,
        onPressed: () => DevicePickerSheet.show(context),
      ),
      IconButton(
        icon: const Icon(Icons.open_in_full_rounded, size: 18),
        color: colorScheme.onSurfaceVariant,
        tooltip: context.l10n.lyricsImmersive,
        style: _barIconStyle,
        onPressed: () => ImmersiveLyricsScreen.open(context),
      ),
    ];

    // Hide progressively based on the actual available width: first the volume
    // slider, then the volume button.
    return LayoutBuilder(
      builder: (context, constraints) {
        final base = buttons.length * (buttonSize + 4);
        final showVolume = constraints.maxWidth >= base + buttonSize;
        final showSlider =
            constraints.maxWidth >= base + buttonSize + _sliderWidth + 8;
        return Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            for (final b in buttons)
              Padding(padding: const EdgeInsets.only(left: 4), child: b),
            if (showVolume)
              _VolumeControl(showSlider: showSlider, sliderWidth: _sliderWidth),
          ],
        );
      },
    );
  }
}

/// Volume: tap the icon to mute / unmute; dragging applies live and is
/// persisted on release.
class _VolumeControl extends StatelessWidget {
  final bool showSlider;
  final double sliderWidth;

  const _VolumeControl({required this.showSlider, required this.sliderWidth});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final volume = context.select<PlaybackProvider, double>((p) => p.volume);
    final playback = context.read<PlaybackProvider>();

    final icon = volume == 0
        ? Icons.volume_off_rounded
        : volume < 0.5
        ? Icons.volume_down_rounded
        : Icons.volume_up_rounded;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: Icon(icon, size: 18),
          color: colorScheme.onSurfaceVariant,
          tooltip: volume == 0
              ? context.l10n.playerUnmute
              : context.l10n.playerMute,
          style: _barIconStyle,
          onPressed: playback.toggleMute,
        ),
        if (showSlider)
          SizedBox(
            width: sliderWidth,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3.0,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 8),
              ),
              child: Slider(
                value: volume,
                onChanged: (v) => playback.setVolume(v),
                onChangeEnd: (v) => playback.setVolume(v, persist: true),
              ),
            ),
          ),
      ],
    );
  }
}
