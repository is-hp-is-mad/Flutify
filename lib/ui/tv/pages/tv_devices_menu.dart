import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../models/connect_cluster.dart';
import '../../../providers/connect_provider.dart';
import '../../../services/connect/connect_service.dart' show ConnectStatus;
import '../../widgets/connect/connect_actions.dart';
import '../../widgets/connect/connect_device_icon.dart';
import '../../widgets/toast/app_toast.dart';
import '../tv_controls.dart';
import '../tv_lists.dart';
import '../tv_menu.dart';
import '../tv_screen.dart';

/// Where the music plays: this TV or another device of the account. Devices
/// come and go while it is open.
Future<void> showTvDevices(BuildContext context) async {
  unawaited(context.read<ConnectProvider?>()?.refresh());
  final chosen = await showTvPanel<Object>(
    context,
    (context) => const _TvDevices(),
  );
  if (chosen == null || !context.mounted) return;
  switch (chosen) {
    case ConnectDevice():
      await ConnectActions.transferTo(context, chosen);
    case _Choice.here:
      await ConnectActions.takeOver(context);
    case _Choice.output:
      var shown = false;
      try {
        shown =
            await const MethodChannel(
              'flutify/audio_output',
            ).invokeMethod<bool>('showSystemOutputSwitcher') ??
            false;
      } catch (_) {
        // Said below
      }
      if (!shown && context.mounted) {
        AppToast.show(
          context,
          context.l10n.audioOutputSystemUnavailable,
          icon: Icons.speaker_rounded,
          tone: ToastTone.warning,
        );
      }
  }
}

enum _Choice { here, output }

class _TvDevices extends StatelessWidget {
  const _TvDevices();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final connect = context.watch<ConnectProvider?>();
    final joined = connect != null && connect.available;
    final active = connect?.activeDevice;
    final remote = joined && connect.hasRemoteSession;
    final items = <TvMenuItem<Object>>[
      TvMenuItem(
        _Choice.here,
        l10n.connectThisDevice,
        subtitle: remote ? l10n.connectTakeOver : l10n.deviceCurrent,
        icon: Icons.tv_rounded,
        selected: !remote,
      ),
      if (joined)
        for (final device in connect.devices)
          if (device.canPlay || device.id == active?.id)
            TvMenuItem(
              device,
              device.name,
              subtitle: remote && device.id == active?.id
                  ? l10n.deviceCurrent
                  : device.isSameNetwork
                  ? l10n.connectSameNetwork
                  : l10n.deviceSpotifyConnect,
              icon: connectDeviceIcon(device.type),
              selected: remote && device.id == active?.id,
            ),
      if (!remote)
        TvMenuItem(
          _Choice.output,
          l10n.audioOutputSystemSwitcher,
          subtitle: l10n.audioOutputSystemSwitcherSubtitle,
          icon: Icons.speaker_group_rounded,
        ),
    ];
    final note = !joined
        ? l10n.connectUnavailable
        : switch (connect.status) {
            ConnectStatus.connecting ||
            ConnectStatus.idle => l10n.connectConnecting,
            ConnectStatus.offline => l10n.connectOffline,
            ConnectStatus.online =>
              connect.devices.length < 2 && !remote
                  ? l10n.connectNoDevicesHint
                  : '',
          };
    final volume = remote && (active?.supportsVolume ?? false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TvPanelHeader(title: l10n.deviceConnectTitle, subtitle: note),
        if (volume) const _RemoteVolume(),
        Expanded(
          child: TvList(
            row: 1,
            priority: 10,
            count: items.length,
            extent: 66,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, TvMetrics.bottom),
            builder: (context, i, on) =>
                TvMenuRow(item: items[i], selected: on),
            onOk: (i) {
              // Already playing there
              final item = items[i];
              Navigator.of(context).pop(item.selected ? null : item.value);
            },
          ),
        ),
      ],
    );
  }
}

/// How loud the other device is. The volume keys of the remote control change
/// the TV's.
class _RemoteVolume extends StatelessWidget {
  const _RemoteVolume();

  @override
  Widget build(BuildContext context) {
    final connect = context.watch<ConnectProvider>();
    final colors = Theme.of(context).colorScheme;
    final volume = connect.volume.clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: TvZone(
        onMove: (direction, {required held}) {
          if (axisDirectionToAxis(direction) != Axis.vertical) {
            final by = direction == AxisDirection.right ? 0.05 : -0.05;
            connect.setVolume((volume + by).clamp(0.0, 1.0));
            return true;
          }
          return false;
        },
        builder: (context, focused) {
          final ink = TvLook.ink(context, selected: focused);
          return Container(
            height: 60,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: TvLook.fill(context, selected: focused),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(
                  volume == 0
                      ? Icons.volume_off_rounded
                      : Icons.volume_up_rounded,
                  size: 25,
                  color: ink,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: LinearProgressIndicator(
                    value: volume,
                    minHeight: 6,
                    borderRadius: BorderRadius.circular(3),
                    color: focused ? ink : colors.primary,
                    backgroundColor: ink.withValues(alpha: 0.2),
                  ),
                ),
                SizedBox(
                  width: 58,
                  child: Text(
                    '${(volume * 100).round()}%',
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: ink,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
