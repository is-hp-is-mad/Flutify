import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../models/playback_context.dart';
import '../../../models/track.dart';
import '../../../providers/appearance_provider.dart';
import '../../../providers/connect_provider.dart';
import '../../../theme/flutify_tokens.dart';
import '../../widgets/artist_links.dart';
import '../../widgets/connect/remote_progress.dart';
import '../../widgets/connect/remote_transport_controls.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/liquid_glass.dart';
import '../../widgets/marquee_text.dart';
import '../../widgets/menu/apple_more_menu_route.dart';
import '../../widgets/menu/desktop_menu.dart';
import '../../widgets/playback_scrubber.dart';
import '../../widgets/player_controls.dart';
import '../../widgets/text_metrics.dart';
import '../../widgets/track_menu.dart';
import 'device_picker_sheet.dart';
import 'player_lyrics_motion.dart';

/// What the middle area shows.
enum PlayerView { artwork, lyrics, queue }

/// Title + progress bar + playback controls; in the lyrics view they are tucked
/// into a liquid-glass panel so they stay readable while lyrics scroll past
/// above them.
class PlayerSceneControlsGroup extends StatelessWidget {
  final SpotifyTrack track;
  final bool glass;
  final bool remote;
  final bool showTitle;
  final double? lyricsProgress;
  final Widget? footer;

  const PlayerSceneControlsGroup({
    super.key,
    required this.track,
    required this.glass,
    required this.remote,
    this.showTitle = true,
    this.lyricsProgress,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final compactness = lyricsProgress ?? 0.0;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showTitle) PlayerSceneTitleRow(track: track),
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: lerpDouble(16, 4, compactness)!,
          ),
          child: remote
              ? RemoteScrubber(
                  compact: false,
                  compactProgress: lyricsProgress,
                  activeColor: Colors.white,
                  inactiveColor: Colors.white24,
                  labelColor: Colors.white60,
                )
              : PlaybackScrubber(
                  compactProgress: lyricsProgress,
                  activeColor: Colors.white,
                  inactiveColor: Colors.white24,
                  labelColor: Colors.white60,
                ),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: lerpDouble(20, 8, compactness)!,
          ),
          child: remote
              ? const RemoteTransportControls(
                  showModes: true,
                  style: RemoteControlsStyle.glassFull,
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const ShuffleButton(),
                    const SkipButton(next: false),
                    PlayPauseButton(
                      size: lerpDouble(60, 52, compactness)!,
                      iconSize: lerpDouble(34, 44, compactness)!,
                      background: Colors.white.withValues(
                        alpha: 1 - compactness,
                      ),
                      foreground: Color.lerp(
                        Colors.black,
                        Colors.white,
                        compactness,
                      )!,
                      backgroundAnimationDuration: lyricsProgress == null
                          ? kThemeChangeDuration
                          : Duration.zero,
                    ),
                    const SkipButton(next: true),
                    const RepeatButton(),
                  ],
                ),
        ),
        if (footer != null) ...[
          const SizedBox(height: 6),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: lerpDouble(16, 4, compactness)!,
            ),
            child: footer,
          ),
        ],
        const SizedBox(height: 8),
      ],
    );
    if (!glass) return content;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 2),
      child: LiquidGlass(
        borderRadius: context.tokens.radius(22),
        child: content,
      ),
    );
  }
}

/// Applies the expansion enlargement on top of the system / user text scaling
/// (rather than replacing it).
class PlayerSceneExpandScale extends StatelessWidget {
  final ValueListenable<double> scale;
  final double gain;
  final Widget child;

  const PlayerSceneExpandScale({
    super.key,
    required this.scale,
    required this.gain,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
    valueListenable: scale,
    child: child,
    builder: (context, v, child) {
      final media = MediaQuery.of(context);
      final base = media.textScaler.scale(100) / 100;
      return MediaQuery(
        data: media.copyWith(
          textScaler: TextScaler.linear(base * (1 + gain * v)),
        ),
        child: child!,
      );
    },
  );
}

/// The playback source description in the middle of the player screen's top
/// bar: the first line is the type ("Playing from playlist"), the second line
/// is the name.
///
/// For playlists / albums / artists and the like, the second line is the source
/// name; for loose sources such as search results, the queue and
/// recommendations ([PlaybackContext.followsTrack]) the second line is the
/// current track title, updated on every track change. When the second line is
/// empty only the first line remains, and it scrolls only if it doesn't fit;
/// height changes animate smoothly when the line count changes.
class PlayerContextHeader extends StatelessWidget {
  final PlaybackContext playbackContext;
  final SpotifyTrack? track;

  const PlayerContextHeader({
    super.key,
    required this.playbackContext,
    this.track,
  });

  /// Second line text: loose sources follow the current track, everything else
  /// uses the source name.
  static String secondLine(
    PlaybackContext playbackContext,
    SpotifyTrack? track,
  ) {
    if (playbackContext.followsTrack &&
        track != null &&
        track.name.isNotEmpty) {
      return track.name;
    }
    return playbackContext.name.trim();
  }

  @override
  Widget build(BuildContext context) {
    final label = context.l10n.playingFrom(playbackContext);
    final name = secondLine(playbackContext, track);
    final labelStyle = TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.5,
      color: Colors.white.withAlpha(180),
    );
    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (name.isEmpty)
            MarqueeText(
              text: label,
              style: labelStyle,
              textAlign: TextAlign.center,
            )
          else ...[
            Text(
              label,
              style: labelStyle,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              name,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }
}

class PlayerSceneTopBar extends StatelessWidget {
  final SpotifyTrack track;
  final PlaybackContext playbackContext;
  final VoidCallback onConnect;

  const PlayerSceneTopBar({
    super.key,
    required this.track,
    required this.playbackContext,
    required this.onConnect,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 6.0),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
            color: Colors.white,
            tooltip: context.l10n.commonClose,
            // maybePop: let the player screen route do an interruptible
            // collapse (it pops only after landing back on the mini bar)
            onPressed: () => Navigator.maybePop(context),
          ),
          Expanded(
            child: PlayerContextHeader(
              playbackContext: playbackContext,
              track: track,
            ),
          ),
          // The ⋯ button itself turns into a glass blob while the menu is open
          // (AppleMoreMenu)
          AppleMoreMenuSource(
            child: PlayerMenuTheme(
              child: Builder(
                // Separate context so the menu anchors below the button in
                // desktop dialogs
                builder: (buttonContext) => IconButton(
                  icon: const Icon(Icons.more_vert_rounded, size: 22),
                  color: Colors.white,
                  tooltip: context.l10n.commonMoreOptions,
                  onPressed: () => TrackMenu.show(
                    buttonContext,
                    track,
                    onConnect: onConnect,
                    morph: true,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PlayerSceneTitleRow extends StatelessWidget {
  final SpotifyTrack track;
  final bool compact;
  final double lyricsProgress;
  final VoidCallback? onTap;
  final Widget? trailing;

  /// Expansion enlargement progress: only enlarges the title / artist text, not
  /// the button tooltips.
  final ValueListenable<double>? textScale;
  final double textScaleGain;

  const PlayerSceneTitleRow({
    super.key,
    required this.track,
    this.compact = false,
    this.lyricsProgress = 0,
    this.onTap,
    this.trailing,
    this.textScale,
    this.textScaleGain = 0.14,
  });

  @override
  Widget build(BuildContext context) {
    Widget buildTitle(BuildContext context) {
      final theme = Theme.of(context);
      final titleStyle =
          theme.textTheme.titleLarge ?? const TextStyle(fontSize: 22);
      final baseSize = titleStyle.fontSize ?? 22;
      final titleSize = baseSize * (1 - 0.35 * lyricsProgress);
      // With several artists each name is tappable on its own (#113); when the
      // whole block has a tap handler, only the text is shown
      final artist = ArtistLinks(
        artists: track.artists,
        enabled: onTap == null,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: Colors.white70,
          fontWeight: FontWeight.w500,
        ),
      );
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Reserve the unscaled line's measured height. Static text and the
          // marquee can use different line boxes, especially with large text.
          SizedBox(
            height: compact
                ? TextMetrics.lineHeight(
                    context,
                    titleStyle.copyWith(fontWeight: FontWeight.w600),
                  )
                : null,
            child: Align(
              alignment: Alignment.centerLeft,
              heightFactor: 1,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: compact
                    ? PlayerLyricsMotion.curve
                    : Curves.linear,
                switchOutCurve: compact
                    ? PlayerLyricsMotion.curve
                    : Curves.linear,
                child: MarqueeText(
                  text: track.name,
                  key: ValueKey(track.id),
                  style: titleStyle.copyWith(
                    fontSize: compact ? titleSize : null,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 3),
          artist,
        ],
      );
    }

    final title = textScale == null
        ? Builder(builder: buildTitle)
        : PlayerSceneExpandScale(
            scale: textScale!,
            gain: textScaleGain,
            child: Builder(builder: buildTitle),
          );
    return Padding(
      padding: compact
          ? EdgeInsets.zero
          : const EdgeInsets.fromLTRB(24, 8, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: compact
                ? Semantics(
                    button: onTap != null,
                    child: InkWell(
                      key: const ValueKey('player-card-title'),
                      onTap: onTap,
                      canRequestFocus: onTap != null,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          heightFactor: 1,
                          child: title,
                        ),
                      ),
                    ),
                  )
                : title,
          ),
          LikeButton(track: track, size: 28),
          ?trailing,
        ],
      ),
    );
  }
}

/// Bottom bar: Connect devices + lyrics / queue view switch (the current view
/// is highlighted with a small dot).
class PlayerSceneBottomBar extends StatelessWidget {
  final PlayerView view;
  final ValueChanged<PlayerView> onToggle;
  final double? lyricsProgress;
  final Widget? translation;
  final Widget? pin;

  /// Whether there is a lyrics button. The Android player has none: its lyrics
  /// open from the preview under the artwork and close from the small artwork.
  final bool showLyrics;

  /// When non-null, the device entry expands the device list in place at the
  /// bottom of the card instead of opening a popup.
  final ValueNotifier<bool>? devicesOpen;

  const PlayerSceneBottomBar({
    super.key,
    required this.view,
    required this.onToggle,
    this.lyricsProgress,
    this.translation,
    this.pin,
    this.showLyrics = true,
    this.devicesOpen,
  });

  @override
  Widget build(BuildContext context) {
    final deviceName = context.select<ConnectProvider?, String?>(
      (c) => (c?.hasRemoteSession ?? false) ? c?.activeDevice?.name : null,
    );
    final primary = Theme.of(context).colorScheme.primary;
    final deviceColor = deviceName != null ? primary : Colors.white70;

    Widget toggle(PlayerView target, IconData icon, String tooltip) {
      final active = view == target;
      return IconButton(
        tooltip: tooltip,
        isSelected: active,
        onPressed: () => onToggle(target),
        icon: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Icon(icon, color: active ? primary : Colors.white70, size: 22),
            if (active)
              Positioned(
                bottom: -7,
                child: Container(
                  width: 4,
                  height: 4,
                  decoration: BoxDecoration(
                    color: primary,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
      );
    }

    final bar = Padding(
      padding: EdgeInsets.lerp(
        const EdgeInsets.fromLTRB(20, 4, 12, 8),
        const EdgeInsets.symmetric(horizontal: 8),
        lyricsProgress ?? 0,
      )!,
      child: Row(
        children: [
          Expanded(
            // Only the icon/label is a device action. The remaining footer
            // space belongs to the scene's card-reveal gesture.
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              // The device entry is a small capsule button with smaller text so
              // it fits in a narrow card
              child: InkWell(
                borderRadius: context.tokens.pill,
                mouseCursor: SystemMouseCursors.click,
                onTap: devicesOpen == null
                    ? () => DevicePickerSheet.show(context)
                    : () {
                        context.read<ConnectProvider?>()?.refresh();
                        devicesOpen!.value = !devicesOpen!.value;
                      },
                child: ConstrainedBox(
                  // The tap target stays 48 high; visually it is just a small
                  // capsule
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  child: Center(
                    widthFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.10),
                        borderRadius: context.tokens.pill,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 6.0,
                          horizontal: 10.0,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.devices_rounded,
                              size: 14,
                              color: deviceColor,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                deviceName ?? context.l10n.playerThisDevice,
                                style: TextStyle(
                                  color: deviceColor,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 10,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          ?translation,
          ?pin,
          if (showLyrics)
            toggle(
              PlayerView.lyrics,
              Icons.lyrics_outlined,
              context.l10n.lyricsTitle,
            ),
          toggle(
            PlayerView.queue,
            Icons.queue_music_rounded,
            context.l10n.queueTitle,
          ),
        ],
      ),
    );
    final open = devicesOpen;
    if (open == null) return bar;
    return ValueListenableBuilder<bool>(
      valueListenable: open,
      child: bar,
      builder: (context, isOpen, bar) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bar!,
          // The device list sits below the bottom bar, right under the
          // "Listening on this device" button in the bottom-left corner
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: isOpen
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: InlineDevicePanel(onClose: () => open.value = false),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

/// The "Pin controls" toggle in the bottom bar: once pinned, the control card
/// no longer collapses into the bottom mini bar when idle.
class PlayerScenePinButton extends StatelessWidget {
  final bool pinned;
  final ValueChanged<bool> onChanged;

  const PlayerScenePinButton({
    super.key,
    required this.pinned,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return IconButton(
      tooltip: pinned
          ? context.l10n.lyricsUnpinControls
          : context.l10n.lyricsPinControls,
      isSelected: pinned,
      onPressed: () => onChanged(!pinned),
      icon: Icon(
        pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
        color: pinned ? primary : Colors.white70,
        size: 22,
      ),
    );
  }
}

/// The mini bar left at the bottom after the controls collapse (landscape
/// only): artwork, title / artist, like, devices (Connect), play-pause, next.
class PlayerSceneMiniBar extends StatelessWidget {
  final SpotifyTrack track;
  final bool remote;
  final VoidCallback onDevices;

  const PlayerSceneMiniBar({
    super.key,
    required this.track,
    required this.remote,
    required this.onDevices,
  });

  static const _remoteStyle = RemoteControlsStyle(
    foreground: Colors.white,
    muted: Colors.white60,
    playBackground: Colors.white,
    playForeground: Colors.black,
    skipSize: 24,
    playSize: 34,
    playIconSize: 20,
    gap: 0,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final deviceActive = context.select<ConnectProvider?, bool>(
      (c) => c?.hasRemoteSession ?? false,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          CoverImage(
            url: track.coverUrl,
            size: 34,
            borderRadius: BorderRadius.circular(7),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  track.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  track.artistNames,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: Colors.white70,
                  ),
                ),
              ],
            ),
          ),
          LikeButton(track: track, size: 20),
          IconButton(
            tooltip: context.l10n.deviceConnectShort,
            visualDensity: VisualDensity.compact,
            onPressed: onDevices,
            icon: Icon(
              Icons.devices_rounded,
              size: 19,
              color: deviceActive ? theme.colorScheme.primary : Colors.white70,
            ),
          ),
          if (remote)
            const RemoteTransportControls(showModes: false, style: _remoteStyle)
          else ...[
            const PlayPauseButton(size: 34, iconSize: 20),
            const SkipButton(
              next: true,
              size: 24,
              constraints: BoxConstraints.tightFor(width: 32, height: 32),
            ),
          ],
        ],
      ),
    );
  }
}

/// The player screen is drawn with a dark theme throughout (title and buttons
/// are always white), but the ⋯ menu follows the app's light / dark mode, as on
/// the album page.
///
/// Wraps the ⋯ button: the menu captures the theme from the button's context,
/// so in light mode it is black text on white. At desktop widths ⋯ uses
/// [DesktopMenu], and [MenuFollowsThemeScope] makes its glass / soft-glass menu
/// take light / dark from this theme too, rather than forcing dark or flipping
/// based on artwork brightness. The action panel on the Apple Music 7.0 player
/// screen likewise follows night mode (`background_color_layer1`,
/// `label_color`).
class PlayerMenuTheme extends StatelessWidget {
  const PlayerMenuTheme({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final appearance = context.watch<AppearanceProvider?>();
    if (appearance == null) return child;
    return Theme(
      data: appearance.theme(AppearanceProvider.brightnessOf(context)),
      child: MenuFollowsThemeScope(child: child),
    );
  }
}
