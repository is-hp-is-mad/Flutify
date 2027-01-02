import 'dart:async';

import 'package:just_audio/just_audio.dart';

import '../../models/equalizer.dart';
import '../protocol/progressive_download.dart';
import 'audio_engine.dart';
import 'equalizer_engine.dart';

/// Routing audio engine: local files/streams -> just_audio engine; DRM
/// tracks -> EME engine.
///
/// Exposes unified streams and methods to PlaybackProvider; only one engine
/// produces sound at a time (the other is stopped first when switching
/// tracks). Position/duration/state streams forward only the active engine's
/// events, so the engines' events never mix.
class RoutedAudioEngine
    implements AudioEngine, PositionSyncable, EqualizerEngine {
  final AudioEngine _local;
  final AudioEngine _eme;

  /// The currently active engine; null means neither has loaded.
  AudioEngine? _active;

  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration?>.broadcast();
  final _stateController = StreamController<PlayerState>.broadcast();

  RoutedAudioEngine({required this._local, required this._eme}) {
    _local.positionStream.listen((d) {
      if (identical(_active, _local)) _positionController.add(d);
    });
    _local.durationStream.listen((d) {
      if (identical(_active, _local)) _durationController.add(d);
    });
    _local.playerStateStream.listen((s) {
      if (identical(_active, _local)) _stateController.add(s);
    });
    _eme.positionStream.listen((d) {
      if (identical(_active, _eme)) _positionController.add(d);
    });
    _eme.durationStream.listen((d) {
      if (identical(_active, _eme)) _durationController.add(d);
    });
    _eme.playerStateStream.listen((s) {
      if (identical(_active, _eme)) _stateController.add(s);
    });
  }

  /// Marks the active engine and pauses the other one (called when switching
  /// tracks, before loading the new source).
  AudioEngine _activate(AudioEngine engine) {
    final other = identical(engine, _local) ? _eme : _local;
    _active = engine;
    other.pause();
    return engine;
  }

  @override
  Future<void> playFile(
    String path, {
    Duration? initialPosition,
    bool autoplay = true,
  }) => _activateLocal().playFile(
    path,
    initialPosition: initialPosition,
    autoplay: autoplay,
  );

  @override
  Future<void> playStream(
    ProgressiveAudio audio, {
    Duration? initialPosition,
    bool autoplay = true,
  }) => _activateLocal().playStream(
    audio,
    initialPosition: initialPosition,
    autoplay: autoplay,
  );

  @override
  Future<void> playEme(
    EmeTrackContent content, {
    Duration? initialPosition,
    bool autoplay = true,
  }) =>
      // Defaults to browser EME; native DRM engines (Windows / Android)
      // switch to their own type once the source is in place.
      (_markWebView()).playEme(
        content,
        initialPosition: initialPosition,
        autoplay: autoplay,
      );

  AudioEngine _markWebView() {
    activePlaybackEngine.value = PlaybackEngineKind.webView;
    return _activate(_eme);
  }

  AudioEngine _activateLocal() {
    activePlaybackEngine.value = PlaybackEngineKind.localPlayer;
    return _activate(_local);
  }

  AudioEngine get _current => _active ?? _local;

  @override
  Stream<Duration> get positionStream => _positionController.stream;
  @override
  Stream<Duration?> get durationStream => _durationController.stream;
  @override
  Stream<PlayerState> get playerStateStream => _stateController.stream;
  @override
  Stream<EmePlaybackException> get emeErrors => _eme.emeErrors;

  @override
  Duration get position => _current.position;
  @override
  Duration? get duration => _current.duration;
  @override
  bool get isPlaying => _current.isPlaying;
  @override
  bool get hasSource => _current.hasSource;

  @override
  Future<void> play() => _current.play();
  @override
  Future<void> pause() => _current.pause();
  @override
  Future<void> seek(Duration position) => _current.seek(position);
  @override
  Future<void> setVolume(double volume) {
    // Volume is sent to both engines, so it is kept after switching engines.
    _eme.setVolume(volume);
    return _local.setVolume(volume);
  }

  @override
  Future<void> setEqualizer(EqualizerCurve? curve) => Future.wait([
    for (final engine in [_eme, _local])
      if (engine case final EqualizerEngine e) e.setEqualizer(curve),
  ]);

  @override
  Future<void> stop() => _current.stop();

  @override
  Future<void> syncPosition() async {
    if (_current case final PositionSyncable syncable) {
      await syncable.syncPosition();
    }
  }

  @override
  void dispose() {
    _local.dispose();
    _eme.dispose();
  }
}
