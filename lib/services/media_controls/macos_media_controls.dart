import 'dart:async';

import 'package:flutter/services.dart';

import 'system_media_controls.dart';

/// macOS Now Playing + media keys (Control Center, Touch Bar, keyboard F7-F9).
///
/// The native side is in `macos/Runner/MediaControlsChannel.swift`, using the
/// same channel protocol as Windows SMTC (MethodChannel
/// `flutify/media_controls`):
/// - Dart → native: `setTrack` (null clears), `setPlayback` (state, whether
///   skipping is allowed, progress);
/// - native → Dart: `button` (play / pause / toggle / next / previous), `seek`
///   (milliseconds).
/// The system extrapolates progress from rate + elapsedTime, so the timeline
/// doesn't need periodic updates.
class MacOSMediaControls implements SystemMediaControls {
  static const MethodChannel _channel = MethodChannel('flutify/media_controls');

  final StreamController<MediaControlEvent> _events =
      StreamController.broadcast();

  MacOSMediaControls() {
    _channel.setMethodCallHandler(_onCall);
  }

  @override
  Stream<MediaControlEvent> get events => _events.stream;

  @override
  bool get needsPeriodicTimeline => false; // OS uses rate + elapsedTime

  Future<void> _onCall(MethodCall call) async {
    switch (call.method) {
      case 'button':
        final button = MediaButton.values
            .where((b) => b.name == call.arguments)
            .firstOrNull;
        if (button != null) _events.add(MediaButtonEvent(button));
      case 'seek':
        final ms = call.arguments;
        if (ms is int) _events.add(MediaSeekEvent(Duration(milliseconds: ms)));
    }
  }

  @override
  Future<void> setTrack(MediaTrackInfo? track) => _invoke(
    'setTrack',
    track == null
        ? null
        : {
            'title': track.title,
            'artist': track.artist,
            'album': track.album,
            'artUrl': track.artUrl,
            'durationMs': track.duration.inMilliseconds,
          },
  );

  @override
  Future<void> setPlayback(MediaPlaybackInfo info) => _invoke('setPlayback', {
    'playing': info.playing,
    'buffering': info.buffering,
    'positionMs': info.position.inMilliseconds,
    'canNext': info.canNext,
    'canPrevious': info.canPrevious,
  });

  /// Silently ignored when the native side is unavailable (e.g. tests, older
  /// runner): media controls are a nice-to-have and must not affect playback.
  Future<void> _invoke(String method, Object? args) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // Ignore
    } on PlatformException {
      // Ignore
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    unawaited(_invoke('setTrack', null));
    _events.close();
  }
}
