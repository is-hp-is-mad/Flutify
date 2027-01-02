import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart'
    show debugPrint, kIsWeb, visibleForTesting;
import 'package:flutter/services.dart'
    show MethodChannel, MissingPluginException, PlatformException;
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';

import '../core/platform/flutify_platform.dart';
import '../models/equalizer.dart';
import '../models/track_playback_exception.dart';
import 'audio/audio_engine.dart';
import 'audio/equalizer_engine.dart';
import 'audio/ohos_just_audio.dart';
import 'downloading_audio_source.dart';
import 'protocol/progressive_download.dart';

/// A thin wrapper around just_audio. Upper layers depend only on the streams
/// and methods exposed here, so tests can swap in a fake implementation (the
/// AudioPlayer instance is not exposed directly).
class AudioPlayerService implements AudioEngine, EqualizerEngine {
  static const MethodChannel _androidFeaturesChannel = MethodChannel(
    'flutify/android_features',
  );

  /// Android 9 (API 28) and older use legacy OpenMAX software/vendor decoders
  /// (such as `OMX.google.vorbis.decoder`) instead of Android 10's Codec2.
  /// Reusing a single ExoPlayer instance across Ogg Vorbis tracks on those
  /// versions can wedge the codec after the first track, so we release and
  /// recreate the player on track switch.
  static const int legacyAndroidRecreateMaxSdk = 28;

  AudioPlayer _player;
  final bool _isOhos;
  final bool _isAndroid;
  final AudioPlayer Function() _playerFactory;
  bool _recreateOnSwitch;
  Future<void>? _androidSdkProbe;
  bool _hasLoadedOnce = false;
  bool _disposed = false;
  double _volume = 1.0;

  /// Counts the songs handed to the player, so that what comes in late for an
  /// earlier one is told apart (also names them in the log).
  int _song = 0;

  /// How many players have been made, and the old ones that are still shutting
  /// down (HarmonyOS and Android player recreation).
  int _playerNumber = 1;
  final Set<Future<void>> _closing = {};

  StreamController<Duration>? _positionCtrl;
  StreamController<Duration?>? _durationCtrl;
  StreamController<PlayerState>? _stateCtrl;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration?>? _durSub;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<PlayerException>? _errorSub;

  AudioPlayerService([
    AudioPlayer? player,
    @visibleForTesting bool? isAndroidOverride,
    @visibleForTesting Future<int?> Function()? androidSdkProvider,
    @visibleForTesting AudioPlayer Function()? playerFactory,
  ]) : _isOhos = player == null && FlutifyPlatform.isOhos,
       _isAndroid =
           player == null &&
           !FlutifyPlatform.isOhos &&
           (isAndroidOverride ?? (!kIsWeb && Platform.isAndroid)),
       _playerFactory = playerFactory ?? _createDefaultPlayer,
       _recreateOnSwitch = player == null && FlutifyPlatform.isOhos,
       _player = player ?? (playerFactory ?? _createDefaultPlayer)() {
    if (_canSwapPlayer) {
      _positionCtrl = StreamController<Duration>.broadcast();
      _durationCtrl = StreamController<Duration?>.broadcast();
      _stateCtrl = StreamController<PlayerState>.broadcast();
      _attachPlayer(_player);
    }
    if (_isAndroid) {
      _androidSdkProbe = _probeAndroidSdk(
        androidSdkProvider ?? _defaultAndroidSdkProvider,
      );
    }
  }

  bool get _canSwapPlayer => _isOhos || _isAndroid;

  static Future<int?> _defaultAndroidSdkProvider() async {
    try {
      return await _androidFeaturesChannel.invokeMethod<int>('sdk');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<void> _probeAndroidSdk(Future<int?> Function() provider) async {
    try {
      final sdk = await provider();
      if (_disposed || sdk == null || sdk <= 0) return;
      if (sdk <= legacyAndroidRecreateMaxSdk) {
        _recreateOnSwitch = true;
        debugPrint(
          '[android-audio] 检测到旧版安卓 (API $sdk <= $legacyAndroidRecreateMaxSdk)，切歌时重建播放器以避免解码器卡死',
        );
      }
    } catch (_) {}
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
    if (_sessionSub != null) {
      _sessionSub?.cancel();
      _sessionSub = player.androidAudioSessionIdStream.listen(
        (_) => unawaited(_equalizeSession()),
      );
    }
    final number = _playerNumber;
    final tag = _isOhos ? 'ohos-audio' : 'android-audio';
    _errorSub = player.errorStream.listen((e) {
      debugPrint(
        '[$tag] 系统播放器报错（播放器 $number，切歌 #$_song）'
        ' code=${e.code} message=${e.message}',
      );
    });
  }

  /// Disposes the current `AudioPlayer` and swaps in a fresh instance.
  ///
  /// - On HarmonyOS, `fluttertpc_just_audio`'s `AudioPlayer.load()` calls an
  ///   un-awaited `avPlayer.stop()` right before `avPlayer.reset()`, racing
  ///   the OHOS AVPlayer state machine (5400102).
  /// - On older Android (API <= 28) or after a load failure on Android,
  ///   releasing the old ExoPlayer before opening the next Ogg Vorbis track
  ///   ensures legacy OpenMAX `MediaCodec` (`OMX.google.vorbis.decoder`) and
  ///   `AudioTrack` resources are cleanly freed before the new player opens.
  Future<bool> _swapPlayer({required int song, bool awaitClose = false}) async {
    final old = _player;
    unawaited(_posSub?.cancel());
    unawaited(_durSub?.cancel());
    unawaited(_stateSub?.cancel());
    unawaited(_errorSub?.cancel());
    final closing = old.dispose().catchError((Object _) {});
    _closing.add(closing);
    unawaited(closing.whenComplete(() => _closing.remove(closing)));
    if (awaitClose) {
      await Future.wait(
        _closing.toList(),
      ).timeout(const Duration(seconds: 1), onTimeout: () => const []);
      if (_disposed || song != _song) return false;
    }
    final next = _playerFactory();
    _player = next;
    _playerNumber++;
    _attachPlayer(next);
    if (_volume != 1.0) {
      unawaited(next.setVolume(_volume).catchError((Object _) {}));
    }
    return true;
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
    if (_isAndroid && _hasLoadedOnce) {
      final probe = _androidSdkProbe;
      if (probe != null) {
        await probe.timeout(
          const Duration(milliseconds: 200),
          onTimeout: () {},
        );
        if (_disposed || song != _song) return;
      }
    }
    var retriedAfterReusedFailure = false;
    for (var attempt = 1; ; attempt++) {
      final shouldSwap =
          _hasLoadedOnce && (_recreateOnSwitch || (_isAndroid && attempt > 1));
      if (shouldSwap) {
        final ok = await _swapPlayer(song: song, awaitClose: _isAndroid);
        if (!ok || _disposed || song != _song) return;
      }
      final reusedExistingPlayer = _hasLoadedOnce && !shouldSwap;
      _hasLoadedOnce = true;
      final target = _player;
      Object failure;
      try {
        await target.setAudioSource(source(), initialPosition: initialPosition);
        // Another song was picked, or playback was stopped, in the meantime
        if (song != _song) return;
        if (attempt > 1) {
          final tag = _isOhos ? 'ohos-audio' : 'android-audio';
          debugPrint('[$tag] 切歌 #$song 第 $attempt 次装载成功');
          if (_isAndroid && retriedAfterReusedFailure && !_recreateOnSwitch) {
            _recreateOnSwitch = true;
            debugPrint('[android-audio] 重建播放器后恢复播放，后续切歌自动重建播放器');
          }
        }
        // just_audio's play() only completes when playback ends / pauses, so it
        // must not be awaited, or it would block later track-switching logic.
        if (autoplay) unawaited(target.play().catchError((Object _) {}));
        return;
      } on PlayerInterruptedException catch (e) {
        if (!_isOhos) return;
        failure = e;
      } catch (e) {
        failure = e;
      }
      if (song != _song) return;
      if (_isOhos) {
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
      } else if (_isAndroid) {
        debugPrint(
          '[android-audio] 切歌 #$song 第 $attempt 次装载失败（播放器 $_playerNumber，'
          '${watch.elapsedMilliseconds}ms，'
          '${stream == null ? '本地文件' : '边下边放，已下 ${(stream.progress * 100).round()}%'}）: $failure',
        );
        if (attempt == 1) {
          retriedAfterReusedFailure = reusedExistingPlayer;
          continue;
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
    if (_isOhos) {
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

  EqualizerCurve? _equalizer;
  StreamSubscription<int?>? _sessionSub;

  @override
  Future<void> setEqualizer(EqualizerCurve? curve) async {
    _equalizer = curve;
    if (_isAndroid) {
      // The song's audio session belongs to the system's equalizer then
      _sessionSub ??= _player.androidAudioSessionIdStream.listen(
        (_) => unawaited(_equalizeSession()),
      );
      await _equalizeSession();
    } else if (!kIsWeb && (Platform.isWindows || Platform.isLinux)) {
      await JustAudioMediaKit.setAudioFilter(mpvFilter(curve));
    }
  }

  static const MethodChannel _effects = MethodChannel('flutify/native_drm');

  Future<void> _equalizeSession() async {
    try {
      await _effects.invokeMethod<void>('setSessionEqualizer', {
        'session': _player.androidAudioSessionId,
        'curve': _equalizer?.toJson(),
      });
    } catch (e) {
      debugPrint('[eq] 系统均衡器不可用: $e');
    }
  }

  /// [curve] for libmpv's `af` property.
  @visibleForTesting
  static String mpvFilter(EqualizerCurve? curve) {
    if (curve == null) return '';
    final bands = [
      for (final (i, gain) in curve.gains.indexed)
        if (gain != 0)
          'equalizer=f=${Equalizer.frequencies[i]}:t=q:w=${Equalizer.q}'
              ':g=${gain.toStringAsFixed(2)}',
    ];
    final preamp = 'volume=${curve.preamp.toStringAsFixed(2)}dB';
    return 'lavfi=[${[preamp, ...bands].join(',')}]';
  }

  @override
  Future<void> stop() async {
    // Ends a load that is still going on
    _song++;
    if (_isOhos) {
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
