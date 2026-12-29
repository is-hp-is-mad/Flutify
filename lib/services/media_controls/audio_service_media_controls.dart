import 'dart:async';

import 'package:audio_service/audio_service.dart' hide MediaButton;
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart'
    show BaseCacheManager;

import 'system_media_controls.dart';

/// Only paths returned by our artwork cache may be shared with the local page.
typedef NowPlayingSink =
    void Function(MediaTrackInfo? track, String? artworkPath);

typedef ArtworkFileResolver = Future<String?> Function(String url);

/// Android / iOS: notification, lock screen and Bluetooth headset button
/// controls via audio_service.
///
/// The audio engine does the actual playback; this [AudioHandler] only shows
/// state and forwards button presses.
class AudioServiceMediaControls implements SystemMediaControls {
  final FlutifyAudioHandler _handler;

  final ArtworkFileResolver? _artworkFile;

  final NowPlayingSink? _nowPlaying;
  int _trackSeq = 0;

  AudioServiceMediaControls._(
    this._handler,
    this._artworkFile,
    this._nowPlaying,
  );

  @visibleForTesting
  AudioServiceMediaControls.withHandler(
    this._handler, [
    this._artworkFile,
    this._nowPlaying,
  ]);

  @visibleForTesting
  static const AudioServiceConfig config = AudioServiceConfig(
    androidNotificationChannelId: 'com.flutify.music.playback',
    androidNotificationChannelName: '播放',
    androidNotificationIcon: 'drawable/ic_stat_music',
    // Allow swiping the notification away and leaving the foreground
    // service while paused.
    androidNotificationOngoing: false,
    androidStopForegroundOnPause: true,
    artDownscaleWidth: 512,
    artDownscaleHeight: 512,
  );

  static Future<AudioServiceMediaControls> init({
    ArtworkFileResolver? artworkFile,
    NowPlayingSink? nowPlaying,
    BaseCacheManager? artworkCache,
  }) async {
    final handler = await AudioService.init(
      builder: FlutifyAudioHandler.new,
      // Loads the covers [artworkFile] could not provide in time
      cacheManager: artworkCache,
      config: config,
    );
    return AudioServiceMediaControls._(handler, artworkFile, nowPlaying);
  }

  @override
  Stream<MediaControlEvent> get events => _handler.events.stream;

  @override
  bool get needsPeriodicTimeline => false; // OS uses updateTime + speed

  @override
  Future<void> setTrack(MediaTrackInfo? track) async {
    final seq = ++_trackSeq;
    if (track == null) {
      _nowPlaying?.call(null, null);
      _handler.mediaItem.add(null);
      _handler.playbackState.add(
        PlaybackState(processingState: AudioProcessingState.idle, speed: 0.0),
      );
      return;
    }
    // WKWebView may become the active iOS media session before the cover
    // is cached. Publish the text immediately on both surfaces.
    final mirror = _nowPlaying;
    if (mirror != null) {
      _handler.mediaItem.add(_mediaItem(track, null));
      mirror(track, null);
      if (track.artUrl.isEmpty) return;
    }
    final stopCount = _handler._stopCount;
    final path = _artworkFile == null
        ? null
        : await _resolveArtPath(track.artUrl);
    if (seq != _trackSeq || stopCount != _handler._stopCount) return;
    final artUri = path == null ? _remoteArtUri(track.artUrl) : Uri.file(path);
    _handler.mediaItem.add(_mediaItem(track, artUri));
    if (path != null) mirror?.call(track, path);
  }

  static Uri? _remoteArtUri(String url) =>
      url.isEmpty ? null : Uri.tryParse(url);

  Future<String?> _resolveArtPath(String url) async {
    if (url.isEmpty) return null;
    String? path;
    try {
      path = await _artworkFile!(url).timeout(const Duration(seconds: 5));
    } catch (_) {
      path = null;
    }
    return path != null && path.isNotEmpty ? path : null;
  }

  static MediaItem _mediaItem(MediaTrackInfo track, Uri? artUri) => MediaItem(
    id: track.id,
    title: track.title,
    artist: track.artist,
    album: track.album,
    duration: track.duration,
    artUri: artUri,
  );

  @override
  Future<void> setPlayback(MediaPlaybackInfo info) async {
    _handler.playbackState.add(
      PlaybackState(
        controls: [
          if (info.canPrevious) MediaControl.skipToPrevious,
          info.playing ? MediaControl.pause : MediaControl.play,
          if (info.canNext) MediaControl.skipToNext,
        ],
        // Declare both MediaSession capabilities and notification buttons.
        // Android 13+ and some OEM system cards read PlaybackState actions
        // instead of the compact notification layout.
        systemActions: {
          MediaAction.play,
          MediaAction.pause,
          MediaAction.playPause,
          MediaAction.stop,
          MediaAction.seek,
          if (info.canPrevious) MediaAction.skipToPrevious,
          if (info.canNext) MediaAction.skipToNext,
        },
        androidCompactActionIndices: [
          for (
            var i = 0;
            i < 1 + (info.canPrevious ? 1 : 0) + (info.canNext ? 1 : 0);
            i++
          )
            i,
        ],
        processingState: info.buffering
            ? AudioProcessingState.buffering
            : AudioProcessingState.ready,
        playing: info.playing,
        updatePosition: info.position,
        speed: info.playing && !info.buffering ? 1.0 : 0.0,
      ),
    );
  }

  @override
  void dispose() {
    unawaited(setTrack(null));
  }
}

class FlutifyAudioHandler extends BaseAudioHandler with SeekHandler {
  final StreamController<MediaControlEvent> events =
      StreamController.broadcast();
  int _stopCount = 0;

  void _button(MediaButton b) => events.add(MediaButtonEvent(b));

  @override
  Future<void> play() async => _button(MediaButton.play);

  @override
  Future<void> pause() async => _button(MediaButton.pause);

  @override
  Future<void> stop() async {
    _button(MediaButton.stop);
    if (!SystemMediaControls.stopEndsSession) return;
    ++_stopCount;
    mediaItem.add(null);
    playbackState.add(
      PlaybackState(processingState: AudioProcessingState.idle, speed: 0.0),
    );
    await super.stop();
  }

  @override
  Future<void> onNotificationDeleted() => stop();

  @override
  Future<void> onTaskRemoved() async {
    if (!playbackState.value.playing) {
      await stop();
    }
  }

  @override
  Future<void> skipToNext() async => _button(MediaButton.next);

  @override
  Future<void> skipToPrevious() async => _button(MediaButton.previous);

  @override
  Future<void> seek(Duration position) async =>
      events.add(MediaSeekEvent(position));
}
