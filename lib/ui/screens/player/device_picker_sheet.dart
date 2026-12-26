import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/platform/flutify_platform.dart';
import '../../../l10n/l10n.dart';
import '../../../providers/connect_provider.dart';
import '../../../providers/playback_provider.dart';
import '../../../services/audio/audio_engine.dart';
import '../../../services/audio/audio_output_service.dart';
import '../../../services/connect/connect_service.dart' show ConnectStatus;
import '../../../theme/flutify_tokens.dart';
import '../../shell/shell_breakpoints.dart';
import '../../widgets/app_modal.dart';
import '../../widgets/connect/connect_actions.dart';
import '../../widgets/connect/connect_device_icon.dart';
import '../../widgets/connect/equalizer_bars.dart';
import '../../widgets/flutify_progress.dart';
import '../../widgets/toast/app_toast.dart';

/// "Connect to a device" panel (Spotify Connect remote control).
///
/// - Desktop: an overlay anchored at the bottom-right above the player bar
///   (same position as the official desktop app); mobile: a bottom sheet;
/// - At the top is the "Current listening device" card: when a remote device
///   is in use it shows its name, bouncing bars, and a volume slider;
///   otherwise "This device";
/// - Other devices are listed below: tap to transfer playback; while a
///   remote device is in use, "This device" is also offered (pauses the
///   remote and continues locally from the same position);
/// - Non-desktop sessions, connecting, disconnected, and no other devices
///   each have an explanation.
class DevicePickerSheet extends StatelessWidget {
  const DevicePickerSheet({super.key});

  /// Width of the desktop overlay.
  static const double panelWidth = 360;

  static Future<void> show(BuildContext context) {
    context.read<ConnectProvider?>()?.refresh();
    final isDesktop = ShellBreakpoints.isDesktop(
      MediaQuery.sizeOf(context).width,
    );
    final hyper = context.tokens.hyperMaterial;
    if (isDesktop || hyper) {
      final tokens = context.tokens;
      return showAppDialog<void>(
        context: context,
        useRootNavigator: true,
        barrierColor: Colors.black26,
        builder: (dialogContext) => AppDialog(
          alignment: isDesktop ? Alignment.bottomRight : Alignment.bottomCenter,
          // Floats above the player bar with a safe gap
          insetPadding: isDesktop
              ? const EdgeInsets.fromLTRB(24, 24, 16, 100)
              : const EdgeInsets.fromLTRB(16, 24, 16, 96),
          backgroundColor: Theme.of(
            dialogContext,
          ).colorScheme.surfaceContainerHigh,
          borderRadius: tokens.radius(24),
          child: const SizedBox(width: panelWidth, child: DevicePickerSheet()),
        ),
      );
    }
    return showAppBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => const DevicePickerSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final connect = context.watch<ConnectProvider?>();
    final maxHeight = MediaQuery.sizeOf(context).height * 0.8;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.deviceConnectTitle,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 16),
              if (connect == null || !connect.available)
                _Notice(
                  icon: Icons.devices_rounded,
                  title: l10n.connectUnavailable,
                )
              else
                _DeviceList(connect: connect),
              // While playing locally, the local audio output device can be
              // switched (irrelevant while a remote device is playing)
              if (!(connect?.hasRemoteSession ?? false))
                const _LocalOutputSection(),
            ],
          ),
        ),
      ),
    );
  }
}

/// Content once Connect is joined: current device card + other device list /
/// status explanation.
class _DeviceList extends StatelessWidget {
  final ConnectProvider connect;

  const _DeviceList({required this.connect});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final active = connect.activeDevice;
    final remoteInUse = connect.hasRemoteSession;
    final others = connect.devices
        .where((d) => d.id != active?.id && d.canPlay)
        .toList();

    final status = switch (connect.status) {
      ConnectStatus.connecting || ConnectStatus.idle => l10n.connectConnecting,
      ConnectStatus.offline => l10n.connectOffline,
      ConnectStatus.online => null,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CurrentDeviceCard(connect: connect),
        if (status != null) ...[
          const SizedBox(height: 12),
          _StatusLine(
            text: status,
            busy: connect.status != ConnectStatus.offline,
          ),
        ],
        const SizedBox(height: 20),
        if (remoteInUse || others.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 6),
            child: Text(
              l10n.connectOtherDevices,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        if (remoteInUse)
          _DeviceTile(
            icon: Icons.computer_rounded,
            title: l10n.connectThisDevice,
            subtitle: l10n.connectTakeOver,
            onTap: () {
              Navigator.of(context).pop();
              ConnectActions.takeOver(context);
            },
          ),
        for (final device in others)
          _DeviceTile(
            icon: connectDeviceIcon(device.type),
            title: device.name,
            subtitle: device.isSameNetwork
                ? l10n.connectSameNetwork
                : l10n.deviceSpotifyConnect,
            onTap: () {
              Navigator.of(context).pop();
              ConnectActions.transferTo(context, device);
            },
          ),
        if (!remoteInUse &&
            others.isEmpty &&
            connect.status == ConnectStatus.online)
          _Notice(
            icon: Icons.devices_other_rounded,
            title: l10n.connectNoDevices,
            subtitle: l10n.connectNoDevicesHint,
          ),
      ],
    );
  }
}

/// "Current listening device" card: accent tonal container + device badge +
/// name / track + bars; with a volume slider when the remote device supports
/// it.
class _CurrentDeviceCard extends StatelessWidget {
  final ConnectProvider connect;

  const _CurrentDeviceCard({required this.connect});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final l10n = context.l10n;
    final remote = connect.hasRemoteSession ? connect.activeDevice : null;
    final localPlaying = context.select<PlaybackProvider, bool>(
      (p) => p.isPlaying,
    );
    final playing = remote != null ? connect.player.isAudible : localPlaying;
    final nowPlaying = remote != null
        ? (connect.remoteTrack?.name ?? connect.player.title)
        : '';
    final accent = tokens.accent;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          accent.withAlpha(30),
          theme.colorScheme.surfaceContainerHighest,
        ),
        borderRadius: tokens.radius(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: tokens.radius(16),
                ),
                child: Icon(
                  remote != null
                      ? connectDeviceIcon(remote.type)
                      : Icons.computer_rounded,
                  color: tokens.onAccent,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.deviceCurrent,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      remote?.name ?? l10n.connectThisDevice,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (nowPlaying.isNotEmpty)
                      Text(
                        nowPlaying,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              EqualizerBars(playing: playing, color: accent, size: 18),
            ],
          ),
          if (remote != null && remote.supportsVolume) ...[
            const SizedBox(height: 10),
            _RemoteVolume(connect: connect),
          ],
        ],
      ),
    );
  }
}

/// Remote device volume: takes effect locally while dragging; requests are
/// throttled by the Provider.
class _RemoteVolume extends StatelessWidget {
  final ConnectProvider connect;

  const _RemoteVolume({required this.connect});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final volume = connect.volume;
    return Row(
      children: [
        Icon(
          volume == 0
              ? Icons.volume_off_rounded
              : (volume < 0.5
                    ? Icons.volume_down_rounded
                    : Icons.volume_up_rounded),
          size: 20,
          color: colorScheme.onSurfaceVariant,
        ),
        Expanded(
          child: Slider(
            value: volume,
            semanticFormatterCallback: (v) =>
                '${context.l10n.connectVolume} ${(v * 100).round()}%',
            onChanged: connect.setVolume,
          ),
        ),
      ],
    );
  }
}

/// Device row: icon badge + name + subtitle; the whole row is tappable.
class _DeviceTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  /// Selected state (local output device): the badge switches to the accent
  /// color.
  final bool selected;

  const _DeviceTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.selected = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    return InkWell(
      borderRadius: tokens.radius(16),
      mouseCursor: SystemMouseCursors.click,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: selected
                    ? theme.colorScheme.primaryContainer
                    : theme.colorScheme.surfaceContainerHighest,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 20,
                color: selected
                    ? theme.colorScheme.onPrimaryContainer
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: selected ? theme.colorScheme.primary : null,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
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
        ),
      ),
    );
  }
}

/// A status row for connecting / disconnected.
class _StatusLine extends StatelessWidget {
  final String text;
  final bool busy;

  const _StatusLine({required this.text, required this.busy});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        SizedBox.square(
          dimension: 14,
          child: busy
              ? const FlutifySpinner(size: 14)
              : Icon(
                  Icons.cloud_off_rounded,
                  size: 14,
                  color: theme.colorScheme.error,
                ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

/// Explanation block: icon + title + optional subtitle (not joined, no other
/// devices).
class _Notice extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;

  const _Notice({required this.icon, required this.title, this.subtitle});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 22, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Device list embedded at the bottom of the player control card (similar to
/// the devices area of Apple's Control Center): current listening device +
/// other devices; tapping transfers playback directly and collapses, without
/// popping an overlay.
class InlineDevicePanel extends StatelessWidget {
  final VoidCallback onClose;

  const InlineDevicePanel({super.key, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final connect = context.watch<ConnectProvider?>();
    if (connect == null || !connect.available) {
      return _InlineRow(
        icon: Icons.devices_rounded,
        title: l10n.connectUnavailable,
      );
    }
    final active = connect.activeDevice;
    final remote = connect.hasRemoteSession ? active : null;
    final others = connect.devices
        .where((d) => d.id != active?.id && d.canPlay)
        .toList();
    final localPlaying = context.select<PlaybackProvider, bool>(
      (p) => p.isPlaying,
    );
    final playing = remote != null ? connect.player.isAudible : localPlaying;
    final accent = context.tokens.accent;
    final status = switch (connect.status) {
      ConnectStatus.connecting || ConnectStatus.idle => l10n.connectConnecting,
      ConnectStatus.offline => l10n.connectOffline,
      ConnectStatus.online => null,
    };
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 190),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _InlineRow(
              icon: remote != null
                  ? connectDeviceIcon(remote.type)
                  : Icons.computer_rounded,
              title: remote?.name ?? l10n.connectThisDevice,
              subtitle: l10n.deviceCurrent,
              highlight: accent,
              trailing: EqualizerBars(
                playing: playing,
                color: accent,
                size: 14,
              ),
            ),
            if (status != null)
              _InlineRow(icon: Icons.sync_rounded, title: status),
            if (remote != null)
              _InlineRow(
                icon: Icons.computer_rounded,
                title: l10n.connectThisDevice,
                subtitle: l10n.connectTakeOver,
                onTap: () {
                  ConnectActions.takeOver(context);
                  onClose();
                },
              ),
            for (final device in others)
              _InlineRow(
                icon: connectDeviceIcon(device.type),
                title: device.name,
                subtitle: device.isSameNetwork
                    ? l10n.connectSameNetwork
                    : l10n.deviceSpotifyConnect,
                onTap: () {
                  ConnectActions.transferTo(context, device);
                  onClose();
                },
              ),
            if (remote == null &&
                others.isEmpty &&
                connect.status == ConnectStatus.online)
              _InlineRow(
                icon: Icons.devices_other_rounded,
                title: l10n.connectNoDevices,
              ),
          ],
        ),
      ),
    );
  }
}

/// A row of the embedded device list: small icon badge + name + subtitle
/// (white text, following the player's dark background).
class _InlineRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? highlight;
  final Widget? trailing;
  final VoidCallback? onTap;

  const _InlineRow({
    required this.icon,
    required this.title,
    this.subtitle,
    this.highlight,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = highlight ?? Colors.white;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      mouseCursor: onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: highlight != null
                    ? highlight!.withValues(alpha: 0.22)
                    : Colors.white12,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 16, color: color),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: color,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 10,
                      ),
                    ),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

/// "Local audio device": switches the output device while playing locally
/// (same as Spotify).
/// - Windows / Linux: lists libmpv output devices and switches directly;
///   when the WebView is producing sound the browser engine does not follow,
///   which is stated honestly;
/// - Android: opens the system output switcher (phone speaker / Bluetooth /
///   headphones);
/// - Also shows the playback engine actually producing sound, to confirm
///   which playback path is in use.
class _LocalOutputSection extends StatefulWidget {
  const _LocalOutputSection();

  @override
  State<_LocalOutputSection> createState() => _LocalOutputSectionState();
}

class _LocalOutputSectionState extends State<_LocalOutputSection> {
  static const _android = MethodChannel('flutify/audio_output');

  @override
  void initState() {
    super.initState();
    // Re-list devices every time the panel opens (headphones may have just
    // been plugged in)
    final service = _read(context);
    if (service != null) unawaited(service.refresh());
  }

  static AudioOutputService? _read(BuildContext context) {
    try {
      return context.read<AudioOutputService?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  Future<void> _openSystemSwitcher() async {
    bool shown;
    try {
      shown =
          await _android.invokeMethod<bool>('showSystemOutputSwitcher') ??
          false;
    } catch (_) {
      shown = false;
    }
    if (!shown && mounted) {
      AppToast.show(
        context,
        context.l10n.audioOutputSystemUnavailable,
        icon: Icons.speaker_rounded,
        tone: ToastTone.warning,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final usesSystemSwitcher =
        !kIsWeb && (Platform.isAndroid || FlutifyPlatform.isOhos);
    final hasService = _read(context) != null;
    if (!usesSystemSwitcher && !hasService) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return ValueListenableBuilder<PlaybackEngineKind?>(
      valueListenable: activePlaybackEngine,
      builder: (context, engine, _) {
        final header = Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6, top: 20),
          child: Text(
            l10n.audioOutputTitle,
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
        final engineLine = engine == null
            ? null
            : Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                child: Text(
                  l10n.playbackEngineCurrent(_engineLabel(l10n, engine)),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              );
        if (usesSystemSwitcher) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              _DeviceTile(
                icon: Icons.speaker_group_rounded,
                title: l10n.audioOutputSystemSwitcher,
                subtitle: l10n.audioOutputSystemSwitcherSubtitle,
                onTap: () => unawaited(_openSystemSwitcher()),
              ),
              ?engineLine,
            ],
          );
        }
        final service = context.watch<AudioOutputService?>()!;
        // WebView2 on Windows can already switch by device name; the Chrome
        // EME host on Linux does not support it yet
        final webView =
            engine == PlaybackEngineKind.webView && Platform.isLinux;
        final options = [AudioOutputDevice.systemDefault, ...service.devices];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: header),
                if (service.loading)
                  const Padding(
                    padding: EdgeInsets.only(top: 14),
                    child: SizedBox.square(
                      dimension: 16,
                      child: FlutifySpinner(size: 16),
                    ),
                  ),
              ],
            ),
            if (webView)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                child: Text(
                  l10n.audioOutputWebViewNote,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            Opacity(
              opacity: webView ? 0.5 : 1,
              child: IgnorePointer(
                ignoring: webView,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final device in options)
                      _DeviceTile(
                        icon: device.isSystemDefault
                            ? Icons.settings_suggest_rounded
                            : _outputIcon(device.label),
                        title: device.isSystemDefault
                            ? l10n.audioOutputSystemDefault
                            : device.label,
                        subtitle: device.id == service.selected
                            ? l10n.audioOutputSelected
                            : null,
                        selected: device.id == service.selected,
                        onTap: () => unawaited(service.select(device.id)),
                      ),
                  ],
                ),
              ),
            ),
            ?engineLine,
          ],
        );
      },
    );
  }

  static String _engineLabel(AppLocalizations l10n, PlaybackEngineKind kind) =>
      switch (kind) {
        PlaybackEngineKind.localPlayer => l10n.playbackEngineLocal,
        PlaybackEngineKind.webView => l10n.playbackEngineWebView,
        PlaybackEngineKind.androidDrm => l10n.playbackEngineAndroid,
      };

  /// Roughly distinguishes headphone / speaker icons by device name.
  static IconData _outputIcon(String label) {
    final name = label.toLowerCase();
    if (name.contains('headphone') ||
        name.contains('headset') ||
        name.contains('耳机') ||
        name.contains('耳機') ||
        name.contains('ヘッドホン') ||
        name.contains('ヘッドフォン') ||
        name.contains('イヤホン') ||
        name.contains('airpods') ||
        name.contains('buds')) {
      return Icons.headphones_rounded;
    }
    if (name.contains('hdmi') || name.contains('display')) {
      return Icons.tv_rounded;
    }
    return Icons.speaker_rounded;
  }
}
