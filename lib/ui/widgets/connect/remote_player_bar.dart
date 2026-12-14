import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../providers/connect_provider.dart';
import '../../../theme/flutify_tokens.dart';
import '../../screens/player/device_picker_sheet.dart';
import '../../screens/player/full_player_sheet.dart';
import '../../shell/shell_layout_controller.dart';
import '../desktop_player_bar.dart';
import '../marquee_text.dart';
import '../playback_status_button.dart';
import '../player_bar_cover.dart';
import 'connect_device_icon.dart';
import 'remote_progress.dart';
import 'remote_transport_controls.dart';

/// Remote mode of the desktop player bar: content and buttons act on the remote
/// device in use.
///
/// The same floating liquid-glass capsule as the local player bar (track on the
/// left / controls + progress in the middle / device and volume on the right),
/// with an accent-colored "Playing on {device}" strip merged into the capsule's
/// bottom (full width, corners following the capsule). Tapping the strip or the
/// device button opens the device panel; tapping the cover opens the
/// full-screen player (available in remote mode too).
class RemotePlayerBar extends StatelessWidget {
  const RemotePlayerBar({super.key});

  /// Visible height of the strip (included in the capsule); the total reserved
  /// space is computed separately (see [reservedHeight]).
  static const double stripHeight = 21;
  static const double reservedHeight =
      DesktopPlayerBar.reservedHeight + stripHeight;

  @override
  Widget build(BuildContext context) {
    return PlayerBarGlassCapsule(
      attachment: const RemotePlayingStrip(height: stripHeight),
      attachmentVisibleHeight: stripHeight,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final sideWidth = (constraints.maxWidth * 0.28).clamp(160.0, 300.0);
          return Row(
            children: [
              SizedBox(width: sideWidth, child: const _RemoteTrackInfo()),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 620),
                    child: const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [RemoteTransportControls(), RemoteScrubber()],
                    ),
                  ),
                ),
              ),
              SizedBox(width: sideWidth, child: const _RemoteRightControls()),
            ],
          );
        },
      ),
    );
  }
}

/// Remote track: cover + title + artist (falls back to the album name until
/// filled in).
class _RemoteTrackInfo extends StatelessWidget {
  const _RemoteTrackInfo();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final connect = context.watch<ConnectProvider>();
    final player = connect.player;
    final track = connect.remoteTrack;
    final title = track?.name ?? player.title;
    final subtitle = track?.artistNames ?? player.albumTitle;
    final layout = context.watch<ShellLayoutController?>();
    return Row(
      children: [
        // Tapping the cover: opens "Now playing" when the right panel is
        // closed; without the three-column shell opens the full-screen player
        // (same as the local player bar).
        PlayerBarCover(
          url: track?.coverUrl ?? player.imageUrl,
          layout: layout,
          onOpenFallback: layout == null
              ? () => FullPlayerSheet.show(context)
              : null,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MarqueeText(
                text: title,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Right side: now playing / lyrics (right panel tabs, also available for the
/// remote track) + device button (accent-colored to show remote control) +
/// remote volume.
class _RemoteRightControls extends StatelessWidget {
  const _RemoteRightControls();

  static const double _sliderWidth = 92;
  static const double _buttonSize = 36;
  static final ButtonStyle _style = IconButton.styleFrom(
    fixedSize: const Size.square(_buttonSize),
    minimumSize: const Size.square(_buttonSize),
    padding: EdgeInsets.zero,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final connect = context.watch<ConnectProvider>();
    final device = connect.activeDevice;
    // The now-playing button: toggles the right panel within the three-column
    // shell; without the shell (player bar used on its own) falls back to the
    // bottom lyrics sheet.
    final layout = context.watch<ShellLayoutController?>();

    return LayoutBuilder(
      builder: (context, constraints) {
        final showPanels = constraints.maxWidth >= 2 * _buttonSize;
        final used = (showPanels ? 2 : 1) * _buttonSize;
        final showSlider =
            device != null &&
            device.supportsVolume &&
            constraints.maxWidth >= used + _sliderWidth + 8;
        return Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (showPanels) PlaybackStatusButton(layout: layout, style: _style),
            IconButton(
              icon: Icon(
                device == null
                    ? Icons.devices_rounded
                    : connectDeviceIcon(device.type),
                size: 20,
              ),
              color: tokens.accent,
              tooltip: context.l10n.deviceConnectTitle,
              style: _style,
              onPressed: () => DevicePickerSheet.show(context),
            ),
            if (showSlider)
              SizedBox(
                width: _sliderWidth,
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3.0,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 4,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 8,
                    ),
                  ),
                  child: Slider(
                    value: connect.volume,
                    onChanged: connect.setVolume,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Accent-colored "Playing on {device}" strip wrapping the bottom of the player
/// bar capsule: as wide as the capsule, with its two top corners curling up
/// along the capsule's bottom corner arcs ([AttachedStripShape]); tapping opens
/// the device panel.
class RemotePlayingStrip extends StatelessWidget {
  final double height;

  const RemotePlayingStrip({super.key, this.height = 26});

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final device = context.select<ConnectProvider, (String, IconData)?>((c) {
      final d = c.activeDevice;
      return d == null ? null : (d.name, connectDeviceIcon(d.type));
    });
    if (device == null) return const SizedBox.shrink();
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: tokens.onAccent,
      fontWeight: FontWeight.w600,
    );
    // Wraps the capsule's bottom: total height = visible height + capsule
    // corner radius (the curled-up part overlaps the capsule's bottom corners),
    // with the text inside the visible bottom area; full width, corners
    // following the capsule (including the settings page's corner style).
    final corner = tokens.corner(28);
    final shape = AttachedStripShape(cornerRadius: corner);
    return Material(
      color: tokens.accent,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        customBorder: shape,
        mouseCursor: SystemMouseCursors.click,
        onTap: () => DevicePickerSheet.show(context),
        child: SizedBox(
          height: height + corner,
          child: Padding(
            padding: EdgeInsets.only(top: corner),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Icon(device.$2, size: 12, color: tokens.onAccent),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        context.l10n.connectPlayingOn(device.$1),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
