import 'dart:async';

import 'package:flutify_app/models/equalizer.dart';
import 'package:flutify_app/services/audio/audio_engine.dart';
import 'package:flutify_app/services/audio_player_service.dart';
import 'package:flutify_app/services/protocol/progressive_download.dart';
import 'package:just_audio/just_audio.dart';

/// Audio service stand-in that needs no platform channel: records calls and
/// lets tests push player events manually.
class FakeAudioPlayerService implements AudioPlayerService {
  final StreamController<Duration> positionController =
      StreamController<Duration>.broadcast(sync: true);
  final StreamController<Duration?> durationController =
      StreamController<Duration?>.broadcast(sync: true);
  final StreamController<PlayerState> stateController =
      StreamController<PlayerState>.broadcast(sync: true);

  final List<String> playedFiles = [];
  final List<EmeTrackContent> playedEme = [];
  final List<Duration> seeks = [];

  /// Start position for each source load (null means from the beginning).
  final List<Duration?> initialPositions = [];
  double lastVolume = 1.0;
  int pauseCount = 0;
  int stopCount = 0;
  bool _playing = false;
  bool _hasSource = false;

  @override
  Stream<Duration> get positionStream => positionController.stream;
  @override
  Stream<Duration?> get durationStream => durationController.stream;
  @override
  Stream<PlayerState> get playerStateStream => stateController.stream;

  @override
  Stream<EmePlaybackException> get emeErrors => const Stream.empty();

  @override
  Duration get position => Duration.zero;
  @override
  Duration? get duration => null;
  @override
  bool get isPlaying => _playing;
  @override
  bool get hasSource => _hasSource;

  @override
  Future<void> playFile(
    String path, {
    Duration? initialPosition,
    bool autoplay = true,
  }) async {
    playedFiles.add(path);
    initialPositions.add(initialPosition);
    _hasSource = true;
    _playing = autoplay;
  }

  @override
  Future<void> playStream(
    ProgressiveAudio audio, {
    Duration? initialPosition,
    bool autoplay = true,
  }) async {
    playedFiles.add('stream');
    initialPositions.add(initialPosition);
    _hasSource = true;
    _playing = autoplay;
  }

  @override
  Future<void> playEme(
    EmeTrackContent content, {
    Duration? initialPosition,
    bool autoplay = true,
  }) async {
    playedEme.add(content);
    initialPositions.add(initialPosition);
    _hasSource = true;
    _playing = autoplay;
  }

  @override
  Future<void> play() async => _playing = true;
  @override
  Future<void> pause() async {
    ++pauseCount;
    _playing = false;
  }

  @override
  Future<void> seek(Duration position) async => seeks.add(position);
  @override
  Future<void> setVolume(double volume) async => lastVolume = volume;

  /// What the equalizer was set to, in order.
  final List<EqualizerCurve?> equalizers = [];
  @override
  Future<void> setEqualizer(EqualizerCurve? curve) async =>
      equalizers.add(curve);
  @override
  Future<void> stop() async {
    ++stopCount;
    _playing = false;
  }

  @override
  void dispose() {
    positionController.close();
    durationController.close();
    stateController.close();
  }

  /// Simulates the current track finishing.
  void emitCompleted() =>
      stateController.add(PlayerState(true, ProcessingState.completed));
}
