import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:just_audio/just_audio.dart';

import '../models/track_playback_exception.dart';
import 'audio/audio_engine.dart';
import 'downloading_audio_source.dart';
import 'protocol/progressive_download.dart';

/// A thin wrapper around just_audio. Upper layers depend only on the streams
/// and methods exposed here, so tests can swap in a fake implementation (the
/// AudioPlayer instance is not exposed directly).
class AudioPlayerService implements AudioEngine {
  final AudioPlayer _player;

  AudioPlayerService([AudioPlayer? player])
    : _player = player ?? _createDefaultPlayer();

  static AudioPlayer _createDefaultPlayer() {
    if (!kIsWeb && Platform.isAndroid) {
      return AudioPlayer(
        audioLoadConfiguration: const AudioLoadConfiguration(
          androidLoadControl: AndroidLoadControl(
            minBufferDuration: Duration(seconds: 25),
            maxBufferDuration: Duration(seconds: 60),
            bufferForPlaybackDuration: Duration(milliseconds: 500),
            bufferForPlaybackAfterRebufferDuration: Duration(
              milliseconds: 1000,
            ),
          ),
        ),
      );
    }
    return AudioPlayer();
  }

  @override
  Stream<Duration> get positionStream => _player.positionStream;
  @override
  Stream<Duration?> get durationStream => _player.durationStream;
  @override
  Stream<PlayerState> get playerStateStream => _player.playerStateStream;

  /// The just_audio path has no EME runtime errors.
  @override
  Stream<EmePlaybackException> get emeErrors => const Stream.empty();

  @override
  Duration get position => _player.position;
  @override
  Duration? get duration => _player.duration;
  @override
  bool get isPlaying => _player.playing;

  /// Whether a source has been loaded.
  @override
  bool get hasSource => _player.audioSource != null;

  /// Plays a local audio file (a full track downloaded and decrypted via the
  /// protocol path).
  ///
  /// [initialPosition] restores the last playback position. When [autoplay]
  /// is false, it only loads without starting playback. When tracks change in
  /// quick succession, just_audio ends the previous call with "loading
  /// interrupted"; that is expected and returns silently. Other load failures
  /// (corrupt file / unsupported decoder) throw [TrackPlaybackException]
  /// (unavailable), and PlaybackProvider reports it and skips to the next
  /// track.
  @override
  Future<void> playFile(
    String path, {
    Duration? initialPosition,
    bool autoplay = true,
  }) async {
    if (path.isEmpty) return;
    await _setSource(AudioSource.file(path), initialPosition, autoplay);
  }

  /// Streams while downloading: plays a track that is still downloading
  /// (same rules as [playFile]).
  @override
  Future<void> playStream(
    ProgressiveAudio audio, {
    Duration? initialPosition,
    bool autoplay = true,
  }) {
    return _setSource(DownloadingAudioSource(audio), initialPosition, autoplay);
  }

  Future<void> _setSource(
    AudioSource source,
    Duration? initialPosition,
    bool autoplay,
  ) async {
    try {
      await _player.setAudioSource(source, initialPosition: initialPosition);
    } on PlayerInterruptedException {
      return;
    } catch (e) {
      throw TrackPlaybackException(
        TrackPlaybackFailure.unavailable,
        '音频文件无法解码，已跳过',
        e,
      );
    }
    // just_audio's play() only completes when playback ends / pauses, so it
    // must not be awaited, or it would block later track-switching logic.
    if (autoplay) unawaited(_player.play().catchError((Object _) {}));
  }

  /// EME (DRM tracks) is unavailable on the just_audio engine; the routing
  /// engine forwards it to the EME engine.
  @override
  Future<void> playEme(
    EmeTrackContent content, {
    Duration? initialPosition,
    bool autoplay = true,
  }) {
    throw UnimplementedError('just_audio 引擎不支持 EME 播放');
  }

  @override
  Future<void> play() => _player.play();
  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<void> setVolume(double volume) =>
      _player.setVolume(volume.clamp(0.0, 1.0));
  @override
  Future<void> stop() => _player.stop();

  @override
  void dispose() {
    _player.dispose();
  }
}
