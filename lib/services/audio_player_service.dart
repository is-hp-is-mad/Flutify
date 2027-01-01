import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/services.dart' show PlatformException;
import 'package:just_audio/just_audio.dart';

import '../core/platform/flutify_platform.dart';
import '../models/track_playback_exception.dart';
import 'audio/audio_engine.dart';
import 'audio/ohos_just_audio.dart';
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

  /// Counts the songs handed to the player, so that what comes in late for an
  /// earlier one is told apart (also names them in the log).
  int _song = 0;

  /// HarmonyOS: how many players have been made, and the old ones that are
  /// still shutting down.
  int _playerNumber = 1;
  final Set<Future<void>> _closing = {};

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
    if (FlutifyPlatform.isOhos) OhosJustAudio.ensureInstalled();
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
    final number = _playerNumber;
    _errorSub = player.errorStream.listen((e) {
      debugPrint(
        '[ohos-audio] 系统播放器报错（播放器 $number，切歌 #$_song）'
        ' code=${e.code} message=${e.message}',
      );
    });
  }

  /// On HarmonyOS, `fluttertpc_just_audio`'s `AudioPlayer.load()` calls an
  /// un-awaited `avPlayer.stop()` right before `avPlayer.reset()`, while
  /// leaving `isPrepared = true`. That races the OHOS AVPlayer state machine
  /// (throwing 5400102, swallowed when `isPrepared` is true) and skips
  /// `loadUri()` because `avPlayer.state != 'idle'`, leaving the old track
  /// playing. Swapping in a fresh `AudioPlayer` per track gives every track a
  /// clean `idle` AVPlayer instance.
  void _swapOhosPlayer() {
    final old = _player;
    unawaited(_posSub?.cancel());
    unawaited(_durSub?.cancel());
    unawaited(_stateSub?.cancel());
    unawaited(_errorSub?.cancel());
    final next = _createDefaultPlayer();
    _player = next;
    _playerNumber++;
    _attachPlayer(next);
    final closing = old.dispose().catchError((Object _) {});
    _closing.add(closing);
    unawaited(closing.whenComplete(() => _closing.remove(closing)));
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
    await _setSource(() => AudioSource.file(path), initialPosition, autoplay);
  }

  /// Streams while downloading: plays a track that is still downloading
  /// (same rules as [playFile]).
  @override
  Future<void> playStream(
    ProgressiveAudio audio, {
    Duration? initialPosition,
    bool autoplay = true,
  }) {
    return _setSource(
      () => DownloadingAudioSource(audio),
      initialPosition,
      autoplay,
      stream: audio,
    );
  }

  /// HarmonyOS: the waits before a song that failed to load is given to
  /// another new player.
  static const List<Duration> _ohosRetryDelays = [
    Duration(milliseconds: 150),
    Duration(milliseconds: 600),
  ];

  /// A song that took this long to fail is not tried again.
  static const Duration _ohosRetryLimit = Duration(seconds: 15);

  /// Loads the source that [source] makes (a new one each time, because
  /// just_audio ties a source to the player that first loads it).
  ///
  /// On HarmonyOS a failed load says little about the song: the system player
  /// also fails for reasons of its own, and the same song then plays when it is
  /// picked again. So that is done here, each time with a new player, before
  /// the song counts as unplayable.
  Future<void> _setSource(
    AudioSource Function() source,
    Duration? initialPosition,
    bool autoplay, {
    ProgressiveAudio? stream,
  }) async {
    final song = ++_song;
    final watch = Stopwatch()..start();
    for (var attempt = 1; ; attempt++) {
      if (_recreateOnSwitch && _hasLoadedOnce) _swapOhosPlayer();
      _hasLoadedOnce = true;
      final target = _player;
      Object failure;
      try {
        await target.setAudioSource(source(), initialPosition: initialPosition);
        // Another song was picked, or playback was stopped, in the meantime
        if (song != _song) return;
        if (attempt > 1) {
          debugPrint('[ohos-audio] 切歌 #$song 第 $attempt 次装载成功');
        }
        // just_audio's play() only completes when playback ends / pauses, so it
        // must not be awaited, or it would block later track-switching logic.
        if (autoplay) unawaited(target.play().catchError((Object _) {}));
        return;
      } on PlayerInterruptedException catch (e) {
        if (!_recreateOnSwitch) return;
        failure = e;
      } catch (e) {
        failure = e;
      }
      if (song != _song) return;
      if (_recreateOnSwitch) {
        debugPrint(
          '[ohos-audio] 切歌 #$song 第 $attempt 次装载失败（播放器 $_playerNumber，'
          '${watch.elapsedMilliseconds}ms，'
          '${stream == null ? '本地文件' : '边下边放，已下 ${(stream.progress * 100).round()}%'}，'
          '还在关的旧播放器 ${_closing.length} 个）: $failure',
        );
        if (attempt <= _ohosRetryDelays.length &&
            watch.elapsed < _ohosRetryLimit) {
          await Future.wait(
            _closing.toList(),
          ).timeout(const Duration(seconds: 1), onTimeout: () => const []);
          await Future<void>.delayed(_ohosRetryDelays[attempt - 1]);
          if (song != _song) return;
          continue;
        }
        if (_isPlayerTrouble(failure, streaming: stream != null)) {
          throw TrackPlaybackException(
            TrackPlaybackFailure.network,
            '播放失败，请稍后重试',
            failure,
          );
        }
      }
      throw TrackPlaybackException(
        TrackPlaybackFailure.unavailable,
        '音频文件无法解码，已跳过',
        failure,
      );
    }
  }

  /// HarmonyOS errors about the player or the connection, not about the song:
  /// skipping to the next song would not help.
  static bool _isPlayerTrouble(Object failure, {required bool streaming}) {
    if (failure is PlayerInterruptedException) return true;
    if (failure is! PlayerException) return false;
    return switch (failure.code) {
      // Operation not permitted, timeout, media service died
      5400102 || 5400104 || 5400105 => true,
      // Reading failed: the connection, or else a damaged file
      5400103 => streaming,
      // Network errors while reading the source
      >= 5411001 && <= 5411099 => true,
      _ => false,
    };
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
      // `isPlaying = true` when AVPlayer enters `'completed'`, and starts
      // playing again after the next seek because of it: at the end of a
      // list, going back to the start would play the last song for ever. So
      // the port has to hear about this pause. It clears the flag first, and
      // then AVPlayer refuses with `5400102` (`AVPLAYER_STATE_ERROR`), which
      // `PlaybackProvider._playAudio()` would wrap as a network error during
      // auto-next-track.
      try {
        await _player.pause();
      } on PlatformException {
        // Already stopped, which is all that was asked for.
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
    await _player.setVolume(_volume);
  }

  @override
  Future<void> stop() async {
    // Ends a load that is still going on
    _song++;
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
    _song++;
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
