import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../models/connect_cluster.dart';
import '../../../providers/connect_provider.dart';
import '../../../providers/playback_provider.dart';
import '../toast/app_toast.dart';

/// Coordination between local playback and remote devices (involves two
/// Providers, so it lives in the UI layer).
///
/// Every method reads its Providers and ScaffoldMessenger before the first
/// await: the caller (the device panel) usually closes right away, and its
/// context can't be used afterwards.
class ConnectActions {
  ConnectActions._();

  /// Whether the player bar switches to remote mode (rules in
  /// [ConnectProvider.controlsRemote]); call in build, subscribes as needed.
  static bool showRemote(BuildContext context) {
    final remote = context.select<ConnectProvider?, bool>(
      (c) => c?.hasRemoteSession ?? false,
    );
    if (!remote) return false;
    final local = context.select<PlaybackProvider, (bool, bool)>(
      (p) => (p.isPlaying, p.currentTrack != null),
    );
    return context.select<ConnectProvider, bool>(
      (c) => c.controlsRemote(localPlaying: local.$1, localHasTrack: local.$2),
    );
  }

  /// Same as [showRemote] but without subscribing, for use in tap and shortcut
  /// callbacks.
  static bool isRemoteNow(BuildContext context) {
    final connect = context.read<ConnectProvider?>();
    if (connect == null) return false;
    final playback = context.read<PlaybackProvider>();
    return connect.controlsRemote(
      localPlaying: playback.isPlaying,
      localHasTrack: playback.currentTrack != null,
    );
  }

  /// Transfers to a remote device: pauses local playback first so both don't
  /// play at once.
  static Future<void> transferTo(BuildContext context, ConnectDevice device) {
    final playback = context.read<PlaybackProvider>();
    final connect = context.read<ConnectProvider>();
    final report = _reporter(context);
    return _guard(report, () async {
      await playback.pause();
      await connect.transferTo(device);
    });
  }

  /// Continue on this device: pauses the remote device and plays the same track
  /// from the same position locally.
  static Future<void> takeOver(BuildContext context) {
    final connect = context.read<ConnectProvider>();
    final playback = context.read<PlaybackProvider>();
    final report = _reporter(context);
    final track = connect.displayTrack;
    final position = connect.player.positionAt(connect.serverNowMs);
    return _guard(report, () async {
      // The local receiver is online: transfer via Connect so other devices see
      // "Playing on Flutify".
      if (connect.receiverOnline) {
        await connect.transferToReceiver();
        return;
      }
      await connect.pause();
      if (track == null) return;
      await playback.playLocal(
        track,
        startAt: Duration(milliseconds: position),
      );
    });
  }

  /// Runs a remote command; shows a toast on failure (some actions are rejected
  /// for free accounts).
  static Future<void> run(
    BuildContext context,
    Future<void> Function() action,
  ) => _guard(_reporter(context), action);

  static VoidCallback _reporter(BuildContext context) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final message = context.l10n.connectCommandFailed;
    return () => AppToast.showOn(
      messenger,
      message,
      icon: Icons.cast_rounded,
      tone: ToastTone.error,
    );
  }

  static Future<void> _guard(
    VoidCallback report,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } catch (_) {
      report();
    }
  }
}
