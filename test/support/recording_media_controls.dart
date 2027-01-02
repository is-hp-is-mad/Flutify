import 'dart:async';

import 'package:flutify_app/services/media_controls/system_media_controls.dart';

/// A system media card that remembers what it was given.
class RecordingMediaControls implements SystemMediaControls {
  final StreamController<MediaControlEvent> controller =
      StreamController.broadcast(sync: true);
  final List<MediaTrackInfo?> tracks = [];
  final List<MediaPlaybackInfo> playbacks = [];

  MediaTrackInfo? get track => tracks.lastOrNull;
  MediaPlaybackInfo get playback => playbacks.last;

  void press(MediaButton button) => controller.add(MediaButtonEvent(button));
  void seek(Duration position) => controller.add(MediaSeekEvent(position));

  @override
  Stream<MediaControlEvent> get events => controller.stream;

  @override
  bool get needsPeriodicTimeline => false;

  @override
  Future<void> setTrack(MediaTrackInfo? track) async => tracks.add(track);

  @override
  Future<void> setPlayback(MediaPlaybackInfo info) async => playbacks.add(info);

  @override
  void dispose() => controller.close();
}
