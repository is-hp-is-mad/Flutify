import 'dart:async';

import 'system_media_controls.dart';

/// Combines several system media control endpoints into one: state is pushed to
/// each endpoint, and their button events are merged into one stream.
///
/// On Windows this is the SMTC media card + taskbar lyrics, which share
/// MediaControlsSync's local / remote switching and button routing.
class MultiMediaControls implements SystemMediaControls, PositionFollower {
  final List<SystemMediaControls> controls;

  final StreamController<MediaControlEvent> _events =
      StreamController.broadcast();
  final List<StreamSubscription<MediaControlEvent>> _subscriptions = [];

  MultiMediaControls(this.controls) {
    for (final c in controls) {
      _subscriptions.add(c.events.listen(_events.add));
    }
  }

  @override
  Stream<MediaControlEvent> get events => _events.stream;

  @override
  bool get needsPeriodicTimeline =>
      controls.any((c) => c.needsPeriodicTimeline);

  @override
  Future<void> setTrack(MediaTrackInfo? track) =>
      Future.wait([for (final c in controls) c.setTrack(track)]);

  @override
  Future<void> setPlayback(MediaPlaybackInfo info) =>
      Future.wait([for (final c in controls) c.setPlayback(info)]);

  @override
  void followPosition(Duration position) {
    for (final c in controls) {
      if (c case final PositionFollower follower) {
        follower.followPosition(position);
      }
    }
  }

  @override
  void dispose() {
    for (final s in _subscriptions) {
      s.cancel();
    }
    for (final c in controls) {
      c.dispose();
    }
    _events.close();
  }
}
