import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../providers/connect_provider.dart';
import '../../providers/playback_provider.dart';
import '../../services/media_controls/media_controls_sync.dart';
import '../../services/media_controls/system_media_controls.dart';
import '../widgets/connect/connect_actions.dart';
import '../widgets/connect/playback_shortcuts.dart';
import 'tv_remote.dart';

/// The playback keys of a remote control do the same as the ones of a
/// keyboard ([PlaybackShortcuts]): while another device plays, they control
/// that one. On the discovery feed they act on its clip, unless a song plays.
class TvPlayback implements TvPlaybackKeys {
  final BuildContext context;

  const TvPlayback(this.context);

  bool get _playing => ConnectActions.isRemoteNow(context)
      ? context.read<ConnectProvider>().player.isAudible
      : context.read<PlaybackProvider>().isPlaybackActive;

  WatchFeedSource? get _feed {
    final feed = MediaControlsSync.openFeed;
    return feed != null && feed.active && (feed.running || !_playing)
        ? feed
        : null;
  }

  bool _onFeed(MediaButton button) =>
      _feed?.handle(MediaButtonEvent(button)) ?? false;

  @override
  void playPause() {
    if (_onFeed(MediaButton.toggle)) return;
    PlaybackShortcuts.togglePlayPause(context);
  }

  @override
  void play() {
    if (_onFeed(MediaButton.play)) return;
    PlaybackShortcuts.resume(context);
  }

  @override
  void pause() {
    if (_onFeed(MediaButton.pause)) return;
    if (_playing) PlaybackShortcuts.togglePlayPause(context);
  }

  @override
  void next() {
    if (_onFeed(MediaButton.next)) return;
    PlaybackShortcuts.actions(context).next();
  }

  @override
  void previous() {
    if (_onFeed(MediaButton.previous)) return;
    PlaybackShortcuts.actions(context).previous();
  }

  @override
  void seekBy(Duration offset) {
    if (_feed case final feed?) {
      final to = feed.position.value + offset;
      feed.handle(MediaSeekEvent(to < Duration.zero ? Duration.zero : to));
      return;
    }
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
