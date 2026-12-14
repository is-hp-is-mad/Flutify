import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../providers/connect_provider.dart';
import 'connect_actions.dart';

/// Look of the remote control buttons: two variants, the desktop player bar
/// (follows the theme) and the lyrics glass controls (white, large).
class RemoteControlsStyle {
  /// Icon color for previous / next; onSurface when null.
  final Color? foreground;

  /// Color of shuffle / repeat when off; onSurfaceVariant when null.
  final Color? muted;

  /// Play button background and icon colors; onSurface / surface respectively
  /// when null (dark: white background with black icon, light: the reverse).
  final Color? playBackground;
  final Color? playForeground;

  final double skipSize;
  final double modeSize;
  final double playSize;
  final double playIconSize;

  /// Spacing between buttons; when [spread] is true the buttons are distributed
  /// evenly across the available width instead.
  final double gap;
  final bool spread;

  const RemoteControlsStyle({
    this.foreground,
    this.muted,
    this.playBackground,
    this.playForeground,
    this.skipSize = 22,
    this.modeSize = 18,
    this.playSize = 36,
    this.playIconSize = 22,
    this.gap = 10,
    this.spread = false,
  });

  /// Desktop player bar.
  static const RemoteControlsStyle bar = RemoteControlsStyle();

  /// Lyrics liquid-glass controls (same sizes as the local
  /// LyricsGlassControls).
  static const RemoteControlsStyle glass = RemoteControlsStyle(
    foreground: Colors.white,
    muted: Colors.white60,
    playBackground: Colors.white,
    playForeground: Colors.black,
    skipSize: 32,
    modeSize: 24,
    playSize: 56,
    playIconSize: 32,
    gap: 28,
  );

  /// Full version of the lyrics glass controls (desktop immersive): with
  /// shuffle / repeat, buttons sharing the width evenly.
  static const RemoteControlsStyle glassFull = RemoteControlsStyle(
    foreground: Colors.white,
    muted: Colors.white60,
    playBackground: Colors.white,
    playForeground: Colors.black,
    skipSize: 32,
    modeSize: 24,
    playSize: 56,
    playIconSize: 32,
    spread: true,
  );
}

/// Remote playback controls: shuffle / previous / play-pause / next / repeat,
/// all acting on the current active device.
class RemoteTransportControls extends StatelessWidget {
  /// Whether to show shuffle and repeat.
  final bool showModes;
  final RemoteControlsStyle style;

  const RemoteTransportControls({
    super.key,
    this.showModes = true,
    this.style = RemoteControlsStyle.bar,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final connect = context.watch<ConnectProvider>();
    final player = connect.player;
    final l10n = context.l10n;
    final s = style;
    final accent = colorScheme.primary;
    final muted = s.muted ?? colorScheme.onSurfaceVariant;

    Widget button(
      IconData icon,
      String tooltip,
      Future<void> Function() action, {
      required Color color,
      required double size,
    }) {
      // M3 IconButton pads its tap target to 48px by default; tighten it for
      // small icons so everything fits in one player bar row.
      final extent = size <= 22 ? 32.0 : size + 16;
      return IconButton(
        icon: Icon(icon, size: size),
        color: color,
        tooltip: tooltip,
        style: IconButton.styleFrom(
          fixedSize: Size.square(extent),
          minimumSize: Size.square(extent),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: () => ConnectActions.run(context, action),
      );
    }

    final repeatOn = player.repeatContext || player.repeatTrack;
    // Tooltips describe "what happens when tapped", same as the local playback
    // controls.
    final repeatTooltip = player.repeatTrack
        ? l10n.playerRepeatOff
        : (player.repeatContext ? l10n.playerRepeatOneOn : l10n.playerRepeatOn);
    final foreground = s.foreground ?? colorScheme.onSurface;

    final children = <Widget>[
      if (showModes)
        button(
          Icons.shuffle_rounded,
          player.shuffle ? l10n.playerShuffleOff : l10n.playerShuffleOn,
          connect.toggleShuffle,
          color: player.shuffle ? accent : muted,
          size: s.modeSize,
        ),
      button(
        Icons.skip_previous_rounded,
        l10n.playerPrevious,
        connect.skipPrevious,
        color: foreground,
        size: s.skipSize,
      ),
      Material(
        color: s.playBackground ?? colorScheme.onSurface,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          mouseCursor: SystemMouseCursors.click,
          onTap: () => ConnectActions.run(context, connect.togglePlayPause),
          child: SizedBox.square(
            dimension: s.playSize,
            child: Icon(
              player.isAudible ? Icons.pause_rounded : Icons.play_arrow_rounded,
              size: s.playIconSize,
              color: s.playForeground ?? colorScheme.surface,
            ),
          ),
        ),
      ),
      button(
        Icons.skip_next_rounded,
        l10n.playerNext,
        connect.skipNext,
        color: foreground,
        size: s.skipSize,
      ),
      if (showModes)
        button(
          player.repeatTrack ? Icons.repeat_one_rounded : Icons.repeat_rounded,
          repeatTooltip,
          connect.cycleRepeat,
          color: repeatOn ? accent : muted,
          size: s.modeSize,
        ),
    ];

    if (s.spread) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: children,
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) SizedBox(width: s.gap),
          children[i],
        ],
      ],
    );
  }
}
