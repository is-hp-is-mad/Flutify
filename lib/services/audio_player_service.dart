import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/services.dart' show PlatformException;
import 'package:just_audio/just_audio.dart';

import '../core/platform/flutify_platform.dart';
import '../models/track_playback_exception.dart';
import 'audio/audio_engine.dart';
import 'downloading_audio_source.dart';
import 'protocol/progressive_download.dart';

/// A thin wrapper around just_audio. Upper layers depend only on the streams
/// and methods exposed here, so tests can swap in a fake implementation (the
/// AudioPlayer instance is not exposed directly).
class AudioPlayerService implements AudioEngine {
  AudioPlayer _player;
  final bool _recreateOnSwitch;
  bool _hasLoadedOnce = false;
  bool _disposed = false;
  double _volume = 1.0;

  /// HarmonyOS only: the player whose source is still loading.
  AudioPlayer? _loading;

  StreamController<Duration>? _positionCtrl;
  StreamController<Duration?>? _durationCtrl;
  StreamController<PlayerState>? _stateCtrl;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration?>? _durSub;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<PlayerException>? _errorSub;

  AudioPlayerService([AudioPlayer? player])
    : _recreateOnSwitch = player == null && FlutifyPlatform.isOhos,
      _player = player ?? _createDefaultPlayer() {
    if (_recreateOnSwitch) {
      _positionCtrl = StreamController<Duration>.broadcast();
      _durationCtrl = StreamController<Duration?>.broadcast();
      _stateCtrl = StreamController<PlayerState>.broadcast();
      _attachPlayer(_player);
    }
  }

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

  void _attachPlayer(AudioPlayer player) {
    _posSub?.cancel();
    _durSub?.cancel();
    _stateSub?.cancel();
    _errorSub?.cancel();
    _posSub = player.positionStream.listen((d) {
      if (!_disposed && identical(_player, player)) _positionCtrl?.add(d);
    });
    _durSub = player.durationStream.listen((d) {
      if (!_disposed && identical(_player, player)) _durationCtrl?.add(d);
    });
    _stateSub = player.playerStateStream.listen((s) {
      if (!_disposed && identical(_player, player)) _stateCtrl?.add(s);
    });
    // The port only turns these into an idle state, which says nothing about
    // the reason.
    _errorSub = player.errorStream.listen((e) {
      debugPrint('[ohos-audio] 系统播放器报错 code=${e.code} message=${e.message}');
    });
  }

  /// On HarmonyOS, `fluttertpc_just_audio`'s `AudioPlayer.load()` calls an
  /// un-awaited `avPlayer.stop()` right before `avPlayer.reset()`, while
  /// leaving `isPrepared = true`. That races the OHOS AVPlayer state machine
  /// (throwing 5400102, swallowed when `isPrepared` is true) and skips
  /// `loadUri()` because `avPlayer.state != 'idle'`, leaving the old track
  /// playing. Swapping in a fresh `AudioPlayer` per track gives every track a
  /// clean `idle` AVPlayer instance.
  Future<void> _swapOhosPlayer() async {
    final old = _player;
    unawaited(_posSub?.cancel());
    unawaited(_durSub?.cancel());
    unawaited(_stateSub?.cancel());
    unawaited(_errorSub?.cancel());
    final next = _createDefaultPlayer();
    _player = next;
    _attachPlayer(next);
    unawaited(old.dispose().catchError((Object _) {}));
    if (_volume != 1.0) {
      unawaited(next.setVolume(_volume).catchError((Object _) {}));
    }
  }

  @override
  Stream<Duration> get positionStream =>
      _positionCtrl?.stream ?? _player.positionStream;
  @override
  Stream<Duration?> get durationStream =>
      _durationCtrl?.stream ?? _player.durationStream;
  @override
  Stream<PlayerState> get playerStateStream =>
      _stateCtrl?.stream ?? _player.playerStateStream;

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
    if (_recreateOnSwitch && _hasLoadedOnce) {
      await _swapOhosPlayer();
    }
    _hasLoadedOnce = true;
    final target = _player;
    if (_recreateOnSwitch) _loading = target;
    try {
      await target.setAudioSource(source, initialPosition: initialPosition);
    } on PlayerInterruptedException {
      return;
    } catch (e) {
      if (!identical(_player, target)) return;
      throw TrackPlaybackException(
        TrackPlaybackFailure.unavailable,
        '音频文件无法解码，已跳过',
        e,
      );
    } finally {
      if (identical(_loading, target)) _loading = null;
    }
    if (!identical(_player, target)) return;
    if (_recreateOnSwitch && target.volume != _volume) {
      unawaited(target.setVolume(_volume).catchError((Object _) {}));
    }
    // just_audio's play() only completes when playback ends / pauses, so it
    // must not be awaited, or it would block later track-switching logic.
    if (autoplay) unawaited(target.play().catchError((Object _) {}));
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
  Future<void> pause() async {
    if (_recreateOnSwitch) {
      // On HarmonyOS, `fluttertpc_just_audio`'s `MediaAvPlayer` leaves
      // `isPlaying = true` when AVPlayer enters `'completed'`. Calling native
      // `pause()` in `'completed'` (or `'idle'`) throws `5400102`
      // (`AVPLAYER_STATE_ERROR`), which `PlaybackProvider._playAudio()` wraps
      // as a network error during auto-next-track.
      final state = _player.processingState;
      if (state == ProcessingState.completed ||
          state == ProcessingState.idle ||
          !_player.playing) {
        return;
      }
      try {
        await _player.pause();
      } on PlatformException {
        // Guard against an end-of-track race where native AVPlayer reached
        // `'completed'` before Dart received the state event.
      }
      return;
    }
    await _player.pause();
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<void> setVolume(double volume) async {
    _volume = volume.clamp(0.0, 1.0);
    // AVPlayer answers a volume change before it is prepared with a state
    // error (5400102), and the port fails the load in progress with it: a
    // playable song would be reported as broken and skipped. [_setSource]
    // applies the volume once the source is in place.
    if (identical(_loading, _player)) return;
    await _player.setVolume(_volume);
  }

  @override
  Future<void> stop() async {
    if (_recreateOnSwitch) {
      final state = _player.processingState;
      if (state == ProcessingState.idle || state == ProcessingState.completed) {
        return;
      }
      try {
        await _player.stop();
      } on PlatformException {
        // Same OHOS AVPlayer state-machine race guard as pause().
      }
      return;
    }
    await _player.stop();
  }

  @override
  void dispose() {
    _disposed = true;
    _posSub?.cancel();
    _durSub?.cancel();
    _stateSub?.cancel();
    _errorSub?.cancel();
    _positionCtrl?.close();
    _durationCtrl?.close();
    _stateCtrl?.close();
    _player.dispose();
  }
}
