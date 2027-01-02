import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../models/equalizer.dart';
import '../audio/audio_engine.dart';
import 'eme_player.dart' show EmePlayerState;

/// Android native DRM player: wraps the Kotlin-side ExoPlayer (Media3) +
/// Widevine over MethodChannel/EventChannel.
///
/// Why it exists: on some Android WebViews, EME never settles at the
/// createMediaKeys stage (seen on real devices), so the WebView path is
/// unusable; the native ExoPlayer uses the device's MediaDrm and isn't
/// limited by the WebView.
/// The native side only takes two addresses, "loopback HLS playlist URL +
/// license proxy URL"; downloading, auth and playlist localization all stay
/// in Dart for reuse. The API has the same shape as [EmePlayer].
class NativeDrmPlayer {
  static const MethodChannel _method = MethodChannel('flutify/native_drm');
  static const EventChannel _events = EventChannel('flutify/native_drm/events');

  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration>.broadcast();
  final _stateController = StreamController<EmePlayerState>.broadcast();

  Stream<Duration> get positionStream => _positionController.stream;
  Stream<Duration> get durationStream => _durationController.stream;
  Stream<EmePlayerState> get stateStream => _stateController.stream;

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration get position => _position;
  Duration get duration => _duration;

  /// The most recent native playback error (updated with the error events on
  /// [stateStream]).
  EmePlaybackException? lastError;

  StreamSubscription<dynamic>? _eventSub;

  NativeDrmPlayer() {
    _eventSub = _events.receiveBroadcastStream().listen(
      _onEvent,
      onError: (Object e) => debugPrint('[ndrm] 事件流异常: $e'),
    );
  }

  /// Plays a track: the local loopback HLS playlist + the license/provision
  /// proxy addresses (on track changes the native side reuses the instance
  /// and calls setMediaItem again).
  Future<void> play({
    required String hlsUrl,
    required String licenseUrl,
    required String provisionUrl,
    bool autoplay = true,
    Duration initialPosition = Duration.zero,
  }) async {
    lastError = null;
    debugPrint('[ndrm] play: $hlsUrl');
    try {
      await _safe('play', {
        'hlsUrl': hlsUrl,
        'licenseUrl': licenseUrl,
        'provisionUrl': provisionUrl,
        'autoplay': autoplay,
        'positionMs': initialPosition.inMilliseconds,
      });
    } on PlatformException catch (e) {
      if (e.code != widevineMissingCode) rethrow;
      // The device has no Widevine CDM (some car head units): decryption is
      // impossible, retrying won't help (issue #133).
      throw lastError = EmePlaybackException(
        '${e.code}: ${e.message}',
        isWidevineMissing: true,
        cause: e,
      );
    }
  }

  /// Error code of a native play call refused because the device has no
  /// Widevine CDM (matches NativeDrmPlugin.WIDEVINE_MISSING).
  static const String widevineMissingCode = 'ndrm_widevine_missing';

  Future<void> pause() => _safe('pause');
  Future<void> resume() => _safe('resume');
  Future<void> seek(Duration pos) =>
      _safe('seek', {'positionMs': pos.inMilliseconds});
  Future<void> setVolume(double v) =>
      _safe('setVolume', {'volume': v.clamp(0.0, 1.0)});
  Future<void> setEqualizer(EqualizerCurve? curve) =>
      _safe('setEqualizer', {'curve': curve?.toJson()});
  Future<void> stop() => _safe('stop');

  Future<void> _safe(String method, [Map<String, dynamic>? args]) async {
    try {
      await _method.invokeMethod<void>(method, args);
    } catch (e) {
      debugPrint('[ndrm] $method 调用失败: $e');
      rethrow;
    }
  }

  void _onEvent(dynamic raw) {
    if (raw is! Map) return;
    switch (raw['type']) {
      case 'position':
        _position = Duration(
          milliseconds: (raw['position'] as num?)?.toInt() ?? 0,
        );
        final dur = (raw['duration'] as num?)?.toInt() ?? 0;
        if (dur > 0) {
          final d = Duration(milliseconds: dur);
          if (d != _duration) {
            _duration = d;
            _durationController.add(d);
          }
        }
        _positionController.add(_position);
      case 'state':
        // System audio focus or unplugging headphones can also trigger a
        // pause, so we can't rely only on Dart's pause command.
        switch (raw['state']) {
          case 'buffering':
            _stateController.add(EmePlayerState.buffering);
          case 'ready':
            if (raw['playing'] == true) {
              _stateController.add(EmePlayerState.playing);
            } else if (raw['suppressed'] == true) {
              // A transient audio focus loss holds playback back while it is
              // still meant to play: report it as buffering so the session
              // stays active and the Android media service keeps the
              // foreground (it could not enter it again from the
              // background once focus returns).
              _stateController.add(EmePlayerState.buffering);
            } else {
              _stateController.add(EmePlayerState.paused);
            }
          case 'ended':
            _stateController.add(EmePlayerState.ended);
        }
      case 'log':
        // Native DRM / decoder / audio output diagnostics (no keys or
        // tokens), kept in the shared diagnostic log.
        final message = raw['message'];
        if (message is String && message.isNotEmpty) {
          debugPrint('[ndrm] $message');
        }
      case 'error':
        final msg = '${raw['code']}: ${raw['message']}';
        debugPrint('[ndrm] 播放错误: $msg');
        // Native errors also cover media and provisioning. Authentication is
        // classified by the Dart relay, not by digits in this generic message.
        lastError = EmePlaybackException(
          msg,
          // No audio track could be selected because the DRM scheme isn't
          // supported: same as a missing CDM for the user.
          isWidevineMissing: raw['widevineMissing'] == true,
        );
        _stateController.add(EmePlayerState.error);
    }
  }

  Future<void> dispose() async {
    await _eventSub?.cancel();
    await _safe('dispose');
  }
}
