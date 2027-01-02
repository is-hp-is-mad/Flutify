import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../../models/equalizer.dart';
import '../audio/audio_engine.dart';
import '../audio/equalizer_engine.dart';
import '../protocol/progressive_download.dart';
import 'eme_player.dart';
import 'fairplay.dart';

/// EME audio engine: plays DRM-encrypted tracks in a hidden WebView2
/// (Widevine + HLS.js).
///
/// Adapts [EmePlayer] to [AudioEngine] (just_audio semantics) so
/// PlaybackProvider can call it uniformly. The license proxy (licensePoster /
/// certFetcher) is injected by the wiring layer (it depends on the Web
/// token).
class EmeAudioEngine implements AudioEngine, PositionSyncable, EqualizerEngine {
  final EmePlayer _player;

  /// License proxy: POSTs the CDM's license request body to Spotify and
  /// returns the response.
  final Future<Uint8List> Function(Uint8List request) _licensePoster;

  /// Fetches the Widevine application certificate.
  final Future<Uint8List> Function() _certFetcher;

  /// Expensive desktop WebView startup happens only when DRM playback is used.
  final Future<void> Function()? _initialize;
  Future<void>? _initializing;

  EmeAudioEngine({
    required this._player,
    required this._licensePoster,
    required this._certFetcher,
    this._initialize,
  }) {
    _subs.addAll([
      _player.positionStream.listen((p) {
        if (_disposed) return;
        _position = p;
        _positionController.add(p);
      }),
      _player.durationStream.listen((d) {
        if (_disposed) return;
        _duration = d;
        _durationController.add(d);
      }),
      _player.stateStream.listen(_onState),
    ]);
  }

  final List<StreamSubscription<dynamic>> _subs = [];
  Future<void> _loading = Future.value();
  Future<void> Function()? _retryLocal;
  Duration? _startPosition;

  // ---- state ----
  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration?>.broadcast();
  final _stateController = StreamController<PlayerState>.broadcast();
  final _errorController = StreamController<EmePlaybackException>.broadcast();

  Duration _position = Duration.zero;
  Duration? _duration;
  bool _playing = false;
  ProcessingState _processing = ProcessingState.idle;
  bool _hasSource = false;
  double _volume = 1;
  int _loadGeneration = 0;
  int _intentRevision = 0;
  bool _wantsPlay = false;
  bool _disposed = false;

  void _onState(EmePlayerState s) {
    if (_disposed) return;
    if (s == EmePlayerState.playing && !_wantsPlay) return;
    switch (s) {
      case EmePlayerState.playing:
        _retryLocal = null;
        _playing = true;
        _processing = ProcessingState.ready;
      case EmePlayerState.buffering:
        _processing = ProcessingState.buffering;
      case EmePlayerState.paused:
        _playing = false;
        _processing = ProcessingState.ready;
      case EmePlayerState.ended:
        _playing = false;
        _processing = ProcessingState.completed;
      case EmePlayerState.error:
        // State events are delivered asynchronously: if the next track already
        // started after the error was emitted but before it arrived
        // ([EmePlayer.play] cleared lastError), this one is left over from the
        // previous track. Drop it, so the new track being loaded isn't marked
        // as failed. (EmePlayer already filters proxy failures and page events
        // by generation; this covers the delivery gap.)
        final err = _player.lastError;
        if (err == null) {
          debugPrint('[eme] 忽略上一首残留 error 状态（lastError 已随换歌清空）');
          return;
        }
        // A failed play() promise and a native HLS error can report the
        // same failure. Consume the one retry before queuing the rebuild.
        if (err is LocalPlaylistException) {
          if (!_hasSource) return;
          final retry = _retryLocal;
          if (retry != null) {
            _retryLocal = null;
            _hasSource = false;
            _processing = ProcessingState.buffering;
            _loading = _loading.then((_) => retry());
            _emit();
            return;
          }
        }
        _playing = false;
        _processing = ProcessingState.idle;
        if (_hasSource) {
          // Runtime errors (license / HLS fatal etc., surfacing only after play
          // returns): report them with the cause from [_player.lastError] to
          // PlaybackProvider, which turns them into a user-visible message, and
          // reset _hasSource so the layer above knows a retry needs a full
          // reload
          _hasSource = false;
          _errorController.add(err);
        }
    }
    _emit();
  }

  void _emit() {
    _stateController.add(PlayerState(_playing, _processing));
  }

  @override
  Stream<Duration> get positionStream => _positionController.stream;
  @override
  Stream<Duration?> get durationStream => _durationController.stream;
  @override
  Stream<PlayerState> get playerStateStream => _stateController.stream;
  @override
  Stream<EmePlaybackException> get emeErrors => _errorController.stream;

  @override
  Duration get position => _position;
  @override
  Duration? get duration => _duration;
  @override
  bool get isPlaying => _playing;
  @override
  bool get hasSource => _hasSource;

  @override
  Future<void> playEme(
    EmeTrackContent content, {
    Duration? initialPosition,
    bool autoplay = true,
  }) {
    final generation = ++_loadGeneration;
    _retryLocal = null;
    _startPosition = initialPosition;
    _intentRevision++;
    _wantsPlay = autoplay;
    _hasSource = false;
    _processing = ProcessingState.loading;
    _emit();
    bool current() => !_disposed && generation == _loadGeneration;
    final initFuture = (_initializing ??=
        _initialize?.call() ?? Future.value());
    // The loopback server has only one active playlist and audio slot, so
    // track changes are serialized to keep old requests from overwriting the
    // new track's state.
    final loading = _loading.then((_) async {
      if (!current()) return;
      try {
        await initFuture;
      } catch (_) {
        if (identical(_initializing, initFuture)) _initializing = null;
        if (!current()) return;
        _processing = ProcessingState.idle;
        _emit();
        rethrow;
      }
      if (!current()) return;
      await _player.setVolume(_volume);
      if (!current()) return;
      // macOS / iOS: WKWebView has no Widevine, so only FairPlay works (see
      // EmePlayer.play / fairplay.dart). The license client picks the fairplay
      // endpoints for licensePoster/certFetcher by the same platform default;
      // both sides (the local page's keySystem switch and the proxy endpoint
      // switch) must make the same call, or the endpoints won't match the CDM.
      final fairPlay = useFairPlay;
      if (fairPlay) {
        debugPrint('[eme] WKWebView：启用 FairPlay 全曲播放链路（com.apple.fps）');
      }
      Future<void> startSource() async {
        if (!current()) return;
        await _player.play(
          m4a: File(content.m4aPath),
          m3u8: content.m3u8,
          licensePoster: _licensePoster,
          certFetcher: _certFetcher,
          fairPlay: fairPlay,
          fairPlayFileId: content.fileIdHex,
          autoplay: _wantsPlay,
          initialPosition: _startPosition,
        );
        if (!current()) return;
        _hasSource = true;
        // An error can arrive before the JS call returns.
        if (_player.lastError is LocalPlaylistException) {
          _onState(EmePlayerState.error);
        }
      }

      _retryLocal = () async {
        try {
          await startSource();
        } catch (error) {
          if (!current()) return;
          _playing = false;
          _processing = ProcessingState.idle;
          _errorController.add(
            LocalPlaylistException('本机播放页恢复失败', cause: error),
          );
          _emit();
        }
      };
      await startSource();
    });
    _loading = loading.catchError((Object _) {});
    return loading;
  }

  // The just_audio path isn't available on the EME engine (the routing layer
  // guarantees it's never called)
  @override
  Future<void> playFile(
    String path, {
    Duration? initialPosition,
    bool autoplay = true,
  }) => throw UnimplementedError('EME 引擎不支持本地文件');
  @override
  Future<void> playStream(
    ProgressiveAudio audio, {
    Duration? initialPosition,
    bool autoplay = true,
  }) => throw UnimplementedError('EME 引擎不支持流式下载');

  @override
  Future<void> play() async {
    final revision = ++_intentRevision;
    _wantsPlay = true;
    await _player.resume();
    if (_disposed || revision != _intentRevision) return;
    _playing = true;
    _processing = ProcessingState.ready;
    _emit();
  }

  @override
  Future<void> pause() async {
    final revision = ++_intentRevision;
    _wantsPlay = false;
    await _player.pause();
    if (_disposed || revision != _intentRevision) return;
    _playing = false;
    _emit();
  }

  @override
  Future<void> seek(Duration position) {
    _startPosition = position;
    return _player.seek(position);
  }

  @override
  Future<void> syncPosition() => _player.syncPosition();

  @override
  Future<void> setVolume(double volume) {
    _volume = volume.clamp(0.0, 1.0);
    return _player.setVolume(_volume);
  }

  @override
  Future<void> setEqualizer(EqualizerCurve? curve) =>
      _player.setEqualizer(curve);

  @override
  Future<void> stop() async {
    _loadGeneration++;
    _retryLocal = null;
    final revision = ++_intentRevision;
    _wantsPlay = false;
    await _player.stop();
    if (_disposed || revision != _intentRevision) return;
    _playing = false;
    _processing = ProcessingState.idle;
    _hasSource = false;
    _emit();
  }

  @override
  void dispose() {
    _disposed = true;
    _loadGeneration++;
    _intentRevision++;
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    _subs.clear();
    _player.dispose();
    unawaited(_positionController.close());
    unawaited(_durationController.close());
    unawaited(_stateController.close());
    unawaited(_errorController.close());
  }
}
