import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../models/track.dart';
import '../../../providers/connect_provider.dart';
import '../../../providers/playback_provider.dart';
import 'connect_actions.dart';

/// Source of "now playing": remote while controlling a remote device
/// ([ConnectActions.showRemote]), local otherwise.
///
/// Track-based UIs such as lyrics, the right "Now playing" panel and immersive
/// lyrics take their track and playback state from here, so they switch along
/// when the player bar goes into remote mode. All are called in build
/// (subscribing via `select` internally).
class NowPlayingSource {
  NowPlayingSource._();

  static bool isRemote(BuildContext context) =>
      ConnectActions.showRemote(context);

  /// The current track; null if there is none.
  static SpotifyTrack? track(BuildContext context) {
    if (isRemote(context)) {
      return context.select<ConnectProvider, SpotifyTrack?>(
        (c) => c.displayTrack,
      );
    }
    return context.select<PlaybackProvider, SpotifyTrack?>(
      (p) => p.currentTrack,
    );
  }

  /// Whether audio is currently playing (drives the flowing background etc.).
  static bool isPlaying(BuildContext context) {
    if (isRemote(context)) {
      return context.select<ConnectProvider, bool>((c) => c.player.isAudible);
    }
    return context.select<PlaybackProvider, bool>((p) => p.isPlaying);
  }

  /// For track rows: whether [trackId] is the current track and whether it is
  /// playing. Only compares IDs and returns booleans, so switches between other
  /// tracks don't rebuild this row.
  static (bool current, bool playing) trackState(
    BuildContext context,
    String trackId,
  ) {
    if (isRemote(context)) {
      return context.select<ConnectProvider, (bool, bool)>((c) {
        final current = c.player.trackId == trackId;
        return (current, current && c.player.isAudible);
      });
    }
    return context.select<PlaybackProvider, (bool, bool)>((p) {
      final current = p.isCurrent(trackId);
      return (current, current && p.isPlaying);
    });
  }
}
