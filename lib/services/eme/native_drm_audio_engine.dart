import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../../models/equalizer.dart';
import '../audio/audio_engine.dart';
import '../audio/equalizer_engine.dart';
import '../protocol/progressive_download.dart';
import 'eme_player.dart';
import 'native_drm_player.dart';

/// Android native DRM audio engine: EmePlayer only runs the local loopback
/// HTTP server (**no WebView**), and actual decryption/playback is handed to
/// the native ExoPlayer (Media3 + the device's Widevine).
///
/// Background: on some Android WebViews, EME never settles at the
/// createMediaKeys stage (seen on real devices), so the WebView path is
/// unusable; the native player has no such limit. The interface is identical
/// to [EmeAudioEngine], and main.dart wires it by platform (Android → this
/// class, desktop → EmeAudioEngine).
class NativeDrmAudioEngine implements AudioEngine, EqualizerEngine {
  /// Host for the local loopback HTTP server (playlist / encrypted m4a /
  /// license and certificate proxy); doesn't do WebView playback.
  final EmePlayer _server;
  final NativeDrmPlayer _player;

  /// License proxy: POSTs the CDM's license request body to Spotify and
  /// returns the response.
  final Future<Uint8List> Function(Uint8List request) _licensePoster;

  /// Fetches the Widevine application certificate.
  final Future<Uint8List> Function() _certFetcher;

  NativeDrmAudioEngine({
    required this._server,
    required this._player,
    required this._licensePoster,
    required this._certFetcher,
  }) {
    _player.positionStream.listen((p) {
      _position = p;
      _positionController.add(p);
    });
    _player.durationStream.listen((d) {
      _duration = d;
      _durationController.add(d);
    });
    _player.stateStream.listen(_onState);
  }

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
  bool _playRequested = false;
  bool _disposed = false;
  int _generation = 0;
  Future<void> _loading = Future.value();

  void _onState(EmePlayerState s) {
    if (_disposed || !_hasSource) return;
    switch (s) {
      case EmePlayerState.playing:
        _playing = _playRequested;
        _processing = ProcessingState.ready;
      case EmePlayerState.buffering:
        _processing = _playRequested
            ? ProcessingState.buffering
            : ProcessingState.ready;
      case EmePlayerState.paused:
        _playing = false;
        _processing = ProcessingState.ready;
      case EmePlayerState.ended:
        if (!_playRequested) return;
        _playRequested = false;
        _playing = false;
        _processing = ProcessingState.completed;
      case EmePlayerState.error:
        _playing = false;
        _processing = ProcessingState.idle;
        if (_hasSource) {
          // Runtime errors (license / DRM session failures etc., surfacing
          // only after play returns): prefer the raw cause from this round's
          // Dart proxy and its auth classification, since Media3 only gives a
          // generic error. Also reset _hasSource so the layer above knows a
          // retry needs a full reload
          _hasSource = false;
          _errorController.add(
            _server.lastError ??
                _player.lastError ??
                const EmePlaybackException('unknown'),
          );
        }
    }
    _emit();
  }

  void _emit() {
    if (_disposed) return;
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
    activePlaybackEngine.value = PlaybackEngineKind.androidDrm;
    final generation = ++_generation;
    _playRequested = autoplay;
    _playing = false;
    _hasSource = false;
    _processing = ProcessingState.loading;
    _emit();
    bool current() => !_disposed && generation == _generation;
    // The loopback server has a single active manifest. Serialize preparation
    // so a late old request cannot replace the new track's server contents.
    final loading = _loading.then((_) async {
      if (!current()) return;
      await _player.pause();
      if (!current()) return;
      final urls = await _server.serveHlsForNative(
        m4a: File(content.m4aPath),
        m3u8: content.m3u8,
        licensePoster: _licensePoster,
        certFetcher: _certFetcher,
      );
      if (!current()) return;
      _hasSource = true;
      try {
        await _player.play(
          hlsUrl: urls.hlsUrl,
          licenseUrl: urls.licenseUrl,
          provisionUrl: urls.provisionUrl,
          autoplay: false,
          initialPosition: initialPosition ?? Duration.zero,
        );
      } catch (_) {
        // The native side refused the track (for example no Widevine): there
        // is no source to resume, and the caller gets the error.
        if (current()) {
          _hasSource = false;
          _playing = false;
          _processing = ProcessingState.idle;
          _emit();
        }
        rethrow;
      }
      if (!current() || !_hasSource) return;
      if (_playRequested) {
        await play();
      } else {
        _processing = ProcessingState.ready;
        _emit();
      }
    });
    _loading = loading.catchError((Object _) {});
    return loading;
  }

  // The just_audio path isn't available on this engine (the routing layer
  // guarantees it's never called)
  @override
  Future<void> playFile(
    String path, {
    Duration? initialPosition,
    bool autoplay = true,
  }) => throw UnimplementedError('原生 DRM 引擎不支持本地文件');
  @override
  Future<void> playStream(
    ProgressiveAudio audio, {
    Duration? initialPosition,
    bool autoplay = true,
  }) => throw UnimplementedError('原生 DRM 引擎不支持流式下载');

  @override
  Future<void> play() async {
    if (_disposed || !_hasSource) return;
    final generation = _generation;
    _playRequested = true;
    await _player.resume();
    // A native error during resume clears the source: don't report playing.
    if (_disposed ||
        generation != _generation ||
        !_playRequested ||
        !_hasSource) {
      return;
    }
    _playing = true;
    _processing = ProcessingState.ready;
    _emit();
  }

  @override
  Future<void> pause() async {
    final generation = ++_generation;
    _playRequested = false;
    _playing = false;
    _processing = _hasSource ? ProcessingState.ready : ProcessingState.idle;
    _emit();
    await _player.pause();
    if (_disposed || generation != _generation) return;
    _playing = false;
    _emit();
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setVolume(double volume) =>
      _player.setVolume(volume.clamp(0.0, 1.0));

  @override
  Future<void> setEqualizer(EqualizerCurve? curve) =>
      _player.setEqualizer(curve);

  @override
  Future<void> stop() async {
    ++_generation;
    _playRequested = false;
    _playing = false;
    _processing = ProcessingState.idle;
    _hasSource = false;
    _emit();
    await _player.stop();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    ++_generation;
    _player.dispose();
  }
}
