import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart'
    show BaseCacheManager;

import '../../core/platform/flutify_platform.dart';
import 'audio_service_media_controls.dart';
import 'macos_media_controls.dart';
import 'ohos_media_controls.dart';
import 'windows_media_controls.dart';

/// Track info handed to the system for display.
class MediaTrackInfo {
  final String id;
  final String title;
  final String artist;
  final String album;
  final String artUrl;
  final Duration duration;

  /// A short clip from the discovery feed instead of a song from the queue.
  /// Its position says nothing about the song, so it has no lyrics.
  final bool preview;

  const MediaTrackInfo({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.artUrl,
    required this.duration,
    this.preview = false,
  });
}

/// Playback state handed to the system.
class MediaPlaybackInfo {
  final bool playing;
  final bool buffering;
  final Duration position;
  final bool canNext;
  final bool canPrevious;

  /// Only for a discovery feed clip ([MediaTrackInfo.preview]), otherwise
  /// null. A muted clip runs on, but counts as not [playing]: nobody hears it,
  /// and "play" is what brings the sound back.
  final bool? muted;

  const MediaPlaybackInfo({
    required this.playing,
    required this.buffering,
    required this.position,
    required this.canNext,
    required this.canPrevious,
    this.muted,
  });
}

/// Actions sent by the system (media keys, taskbar / lock screen media cards,
/// notifications, headset controls).
sealed class MediaControlEvent {
  const MediaControlEvent();
}

enum MediaButton { play, pause, toggle, next, previous, stop }

class MediaButtonEvent extends MediaControlEvent {
  final MediaButton button;
  const MediaButtonEvent(this.button);
}

class MediaSeekEvent extends MediaControlEvent {
  final Duration position;
  const MediaSeekEvent(this.position);
}

/// Controls that run on from the last [SystemMediaControls.setPlayback] and need
/// to know where the song really is. The system's own card does without: there
/// a second more or less goes unnoticed, in lyrics it doesn't.
abstract interface class PositionFollower {
  /// Called for every position the player reports while it plays. A report may
  /// reach the app late, so it can be behind the song.
  void followPosition(Duration position);
}

/// System media controls: SMTC on Windows (taskbar / lock screen media cards,
/// keyboard media keys), Now Playing + MPRemoteCommandCenter on macOS (Control
/// Center / Touch Bar / keyboard media keys), and audio_service on Android /
/// iOS (notifications, lock screen, Bluetooth headset buttons).
abstract class SystemMediaControls {
  Stream<MediaControlEvent> get events;

  /// Updates the track; null clears it (with no current track the system stops
  /// showing the media card).
  Future<void> setTrack(MediaTrackInfo? track);

  Future<void> setPlayback(MediaPlaybackInfo info);

  /// Platforms where the system doesn't extrapolate progress (Windows SMTC)
  /// need periodic timeline updates; platforms that do ignore this.
  bool get needsPeriodicTimeline;

  void dispose();

  /// Whether the system's "stop" ends the media session: Android sends it when
  /// the notification is swiped away, so the card has to stay gone until
  /// something plays again. Elsewhere it is a media key or a card button, and
  /// the card has to stay, or the next press of "play" would reach nobody.
  static bool get stopEndsSession =>
      !kIsWeb &&
      !FlutifyPlatform.isOhos &&
      defaultTargetPlatform == TargetPlatform.android;

  /// Creates the controls for the current platform; returns null on
  /// unsupported platforms (Linux / Web).
  static Future<SystemMediaControls?> create({
    ArtworkFileResolver? artworkFile,
    NowPlayingSink? iosNowPlaying,
    BaseCacheManager? artworkCache,
  }) async {
    if (kIsWeb) return null;
    try {
      if (Platform.isWindows) return WindowsMediaControls();
      if (Platform.isMacOS) return MacOSMediaControls();
      if (FlutifyPlatform.isOhos) return OhosMediaControls();
      if (Platform.isAndroid || Platform.isIOS) {
        return await AudioServiceMediaControls.init(
          artworkFile: artworkFile,
          nowPlaying: Platform.isIOS ? iosNowPlaying : null,
          artworkCache: artworkCache,
        );
      }
    } catch (e) {
      debugPrint('系统媒体控制初始化失败：$e');
    }
    return null;
  }
}
