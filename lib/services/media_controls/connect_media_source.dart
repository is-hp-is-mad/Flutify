import 'dart:async';

import 'package:flutter/foundation.dart';

import '../playback/playback_port.dart';
import 'media_controls_sync.dart';
import 'system_media_controls.dart';

/// While playing on another device, system media controls (taskbar / lock
/// screen / notification media cards, keyboard media keys) follow the remote
/// device:
/// - the card shows the remote track, playback state and progress;
/// - buttons are sent to the remote device.
///
/// When it takes over matches the playback bar's remote mode
/// ([RemoteConnectMediaPort.controlsRemote]). Media keys have no UI for
/// feedback, so failed commands (some actions are rejected for free accounts)
/// are silently ignored.
class ConnectMediaSource implements MediaSourceOverride {
  final RemoteConnectMediaPort connect;
  final LocalPlaybackMediaPort playback;

  ConnectMediaSource(this.connect, this.playback)
    : changes = Listenable.merge([connect, playback]);

  @override
  final Listenable changes;

  @override
  ValueListenable<Duration> get position => connect.position;

  @override
  bool get active => connect.controlsRemote(
    localPlaying: playback.isPlaying,
    localHasTrack: playback.currentTrack != null,
  );

  @override
  MediaTrackInfo? get track {
    final track = connect.displayTrack;
    return track == null ? null : MediaControlsSync.trackInfo(track);
  }

  @override
  MediaPlaybackInfo get playbackInfo => MediaPlaybackInfo(
    playing: connect.player.isAudible,
    buffering: false,
    position: Duration(
      milliseconds: connect.player.positionAt(connect.serverNowMs),
    ),
    canNext: true,
    canPrevious: true,
  );

  @override
  bool handle(MediaControlEvent event) {
    if (!active) return false;
    final Future<void> command = switch (event) {
      MediaButtonEvent(button: MediaButton.play) =>
        connect.player.isAudible
            ? Future<void>.value()
            : connect.togglePlayPause(),
      MediaButtonEvent(button: MediaButton.pause || MediaButton.stop) =>
        connect.pause(),
      MediaButtonEvent(button: MediaButton.toggle) => connect.togglePlayPause(),
      MediaButtonEvent(button: MediaButton.next) => connect.skipNext(),
      MediaButtonEvent(button: MediaButton.previous) => connect.skipPrevious(),
      MediaSeekEvent(:final position) => connect.seekTo(
        position.inMilliseconds,
      ),
    };
    unawaited(command.catchError((Object _) {}));
    return true;
  }
}
