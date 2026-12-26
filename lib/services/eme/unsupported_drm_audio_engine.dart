import 'dart:async';

import 'package:just_audio/just_audio.dart';

import '../audio/audio_engine.dart';
import '../protocol/progressive_download.dart';

/// Placeholder DRM engine for platforms where encrypted-stream decryption is
/// intentionally not implemented yet (currently HarmonyOS / OpenHarmony).
///
/// Unencrypted audio (local files, podcasts, previews) is still routed to the
/// local `just_audio` engine by [RoutedAudioEngine]. When a DRM track is
/// requested, this engine surfaces a clear [EmePlaybackException] instead of
/// crashing or attempting to start a desktop WebView / Chrome host.
class UnsupportedDrmAudioEngine implements AudioEngine {
  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration?>.broadcast();
  final _stateController = StreamController<PlayerState>.broadcast();
  final _emeErrorsController =
      StreamController<EmePlaybackException>.broadcast();

  final String reason;

  UnsupportedDrmAudioEngine({this.reason = '当前平台暂未实现 DRM 音频解密播放'});

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Stream<Duration?> get durationStream => _durationController.stream;

  @override
  Stream<PlayerState> get playerStateStream => _stateController.stream;

  @override
  Stream<EmePlaybackException> get emeErrors => _emeErrorsController.stream;

  @override
  Duration get position => Duration.zero;

  @override
  Duration? get duration => null;

  @override
  bool get isPlaying => false;

  @override
  bool get hasSource => false;

  @override
  Future<void> playFile(
    String path, {
    Duration? initialPosition,
    bool autoplay = true,
  }) => Future.error(UnsupportedError(reason));

  @override
  Future<void> playStream(
    ProgressiveAudio audio, {
    Duration? initialPosition,
    bool autoplay = true,
  }) => Future.error(UnsupportedError(reason));

  @override
  Future<void> playEme(
    EmeTrackContent content, {
    Duration? initialPosition,
    bool autoplay = true,
  }) async {
    final err = EmePlaybackException(reason, isWidevineMissing: true);
    if (!_emeErrorsController.isClosed) {
      _emeErrorsController.add(err);
    }
    throw err;
  }

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> stop() async {}

  @override
  void dispose() {
    unawaited(_positionController.close());
    unawaited(_durationController.close());
    unawaited(_stateController.close());
    unawaited(_emeErrorsController.close());
  }
}
