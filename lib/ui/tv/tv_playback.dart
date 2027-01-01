import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../providers/connect_provider.dart';
import '../../providers/playback_provider.dart';
import '../widgets/connect/connect_actions.dart';
import '../widgets/connect/playback_shortcuts.dart';
import 'tv_remote.dart';

/// The playback keys of a remote control do the same as the ones of a
/// keyboard ([PlaybackShortcuts]): while another device plays, they control
/// that one.
class TvPlayback implements TvPlaybackKeys {
  final BuildContext context;

  const TvPlayback(this.context);

  bool get _playing => ConnectActions.isRemoteNow(context)
      ? context.read<ConnectProvider>().player.isAudible
      : context.read<PlaybackProvider>().isPlaybackActive;

  @override
  void playPause() => PlaybackShortcuts.togglePlayPause(context);

  @override
  void play() => PlaybackShortcuts.resume(context);

  @override
  void pause() {
    if (_playing) playPause();
  }

  @override
  void next() => PlaybackShortcuts.actions(context).next();

  @override
  void previous() => PlaybackShortcuts.actions(context).previous();

  @override
  void seekBy(Duration offset) {
    if (ConnectActions.isRemoteNow(context)) {
      final connect = context.read<ConnectProvider>();
      final to = (connect.position.value + offset).inMilliseconds;
      ConnectActions.run(context, () => connect.seekTo(to < 0 ? 0 : to));
      return;
    }
    final playback = context.read<PlaybackProvider>();
    final length = playback.duration;
    var to = playback.positionNotifier.value + offset;
    if (to < Duration.zero) to = Duration.zero;
    // Up against the end it stays a moment before it
    if (length > Duration.zero && to >= length) {
      to = length - const Duration(seconds: 1);
    }
    playback.seekTo(to);
  }
}
