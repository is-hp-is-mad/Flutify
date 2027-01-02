import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'lyric_chunks.dart';

/// A connected Bluetooth audio (A2DP) device.
class BluetoothAudioDevice {
  final String address;
  final String name;

  /// The device class is car audio / car hands-free.
  final bool isCar;

  const BluetoothAudioDevice({
    required this.address,
    required this.name,
    required this.isCar,
  });

  static BluetoothAudioDevice? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final address = raw['address'];
    if (address is! String || address.isEmpty) return null;
    final name = raw['name'];
    return BluetoothAudioDevice(
      address: address,
      name: name is String ? name : '',
      isCar: raw['isCar'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is BluetoothAudioDevice &&
      other.address == address &&
      other.name == name &&
      other.isCar == isCar;

  @override
  int get hashCode => Object.hash(address, name, isCar);
}

/// A line for live lyrics that the system moves through by itself.
class LiveLyricLine {
  final int startMs;

  /// Empty while nothing is sung.
  final String text;
  final String translation;

  /// [text] in pieces for the Dynamic Island.
  final List<LyricChunk> chunks;

  const LiveLyricLine({
    required this.startMs,
    required this.text,
    this.translation = '',
    this.chunks = const [],
  });
}

/// How the lock screen card looks (iOS).
typedef LiveLyricsStyle = ({bool transparent, bool progress});

/// What live lyrics show: a live notification on Android 16+, a Live Activity
/// (lock screen, Dynamic Island) on iOS 17+.
class LiveLyrics {
  final String trackId;

  final String title;
  final String artist;

  /// The current line; empty while nothing is sung.
  final String line;
  final String translation;

  /// The piece being sung, for the status bar chip. Empty shows the icon only.
  final String chip;

  /// Takes the notification away on its own if nothing new arrives by then,
  /// so that it doesn't stay behind when the app is killed.
  final Duration timeout;

  final bool playing;
  final Duration position;
  final Duration duration;

  /// When [position] was true.
  final DateTime at;

  /// The whole song where the system moves on to the next line by itself
  /// ([LyricBridgePlatform.keepsLiveLyrics]), otherwise null. [line],
  /// [translation] and [chip] are empty then.
  final List<LiveLyricLine>? lines;
  final LiveLyricsStyle style;

  const LiveLyrics({
    required this.trackId,
    required this.title,
    required this.artist,
    this.line = '',
    this.translation = '',
    this.chip = '',
    required this.timeout,
    this.playing = true,
    required this.position,
    required this.duration,
    required this.at,
    this.lines,
    this.style = defaultStyle,
  });

  static const LiveLyricsStyle defaultStyle = (
    transparent: false,
    progress: true,
  );

  /// "Title - artist".
  String get song => artist.isEmpty ? title : '$title - $artist';

  /// Nothing to redraw: same words, and the song wasn't moved to another
  /// position.
  bool looksLike(LiveLyrics? other) =>
      other != null &&
      other.trackId == trackId &&
      other.title == title &&
      other.artist == artist &&
      other.line == line &&
      other.translation == translation &&
      other.chip == chip &&
      other.playing == playing &&
      other.duration == duration &&
      identical(other.lines, lines) &&
      other.style == style &&
      _start.difference(other._start).inMilliseconds.abs() <
          // Without lines only the progress bar depends on it
          (lines == null ? 1500 : 100);

  DateTime get _start => at.subtract(position);
}

/// Whether this phone can show live lyrics.
enum LiveLyricsStatus {
  /// Below Android 16 or iOS 17.
  unsupported,

  /// Notifications are off, or live notifications are, in system settings.
  blocked,
  ready,
}

/// Native capabilities for showing lyrics outside the app (Android, see
/// `LyricBridgePlugin.kt`; iOS only has live lyrics, see `LiveLyrics.swift`). Tests can swap in a fake.
abstract class LyricBridgePlatform {
  Future<bool> isFlyme();

  /// Writes / clears (null) the Flyme status bar lyrics.
  Future<void> setTicker(String? text);

  /// Whether lyrics can go to Bluetooth devices.
  bool get hasBluetooth;

  /// iOS can't start live lyrics in the background, so they stay while paused
  /// and for songs without lyrics. It also delays or refuses updates from there,
  /// so it gets the whole song at once ([LiveLyrics.lines]) and moves from line
  /// to line by itself.
  bool get keepsLiveLyrics;

  Future<LiveLyricsStatus> liveLyricsStatus();

  /// Asks for the notification permission, or opens the system page where
  /// live notifications are allowed.
  Future<void> allowLiveLyrics();

  /// Shows / updates / removes (null) the live lyrics notification.
  Future<void> setLiveLyrics(LiveLyrics? lyrics, {required String channelName});

  Future<bool> hasBluetoothPermission();
  Future<void> requestBluetoothPermission();
  Future<List<BluetoothAudioDevice>> connectedDevices();

  /// Snapshots of connected devices; pushes the current state once on
  /// subscribe.
  Stream<List<BluetoothAudioDevice>> get devices;
}

class MethodChannelLyricBridge implements LyricBridgePlatform {
  static const _methods = MethodChannel('flutify/lyric_bridge');
  static const _events = EventChannel('flutify/bluetooth_audio');

  @override
  final bool hasBluetooth;

  @override
  final bool keepsLiveLyrics;

  MethodChannelLyricBridge()
    : hasBluetooth = Platform.isAndroid,
      keepsLiveLyrics = Platform.isIOS;

  @override
  Future<bool> isFlyme() async =>
      hasBluetooth && (await _methods.invokeMethod<bool>('isFlyme') ?? false);

  @override
  Future<void> setTicker(String? text) =>
      _methods.invokeMethod<void>('setTicker', {'text': text});

  @override
  Future<LiveLyricsStatus> liveLyricsStatus() async =>
      switch (await _methods.invokeMethod<String>('liveLyricsStatus')) {
        'ready' => LiveLyricsStatus.ready,
        'blocked' => LiveLyricsStatus.blocked,
        _ => LiveLyricsStatus.unsupported,
      };

  @override
  Future<void> allowLiveLyrics() =>
      _methods.invokeMethod<void>('allowLiveLyrics');

  @override
  Future<void> setLiveLyrics(
    LiveLyrics? lyrics, {
    required String channelName,
  }) => _methods.invokeMethod<void>(
    'setLiveLyrics',
    lyrics == null
        ? null
        : {
            'channelName': channelName,
            'trackId': lyrics.trackId,
            'song': lyrics.song,
            'title': lyrics.title,
            'artist': lyrics.artist,
            'line': lyrics.line.isEmpty ? lyrics.title : lyrics.line,
            'lyric': lyrics.line,
            'translation': lyrics.translation,
            'chip': lyrics.chip,
            'timeoutMs': lyrics.timeout.inMilliseconds,
            'playing': lyrics.playing,
            'positionMs': lyrics.position.inMilliseconds,
            'durationMs': lyrics.duration.inMilliseconds,
            'transparent': lyrics.style.transparent,
            'progress': lyrics.style.progress,
            'lines': ?lyrics.lines
                ?.map(
                  (l) => {
                    'at': l.startMs,
                    'text': l.text,
                    'translation': l.translation,
                    'chunks': [
                      for (final c in l.chunks) [c.startMs, c.text],
                    ],
                  },
                )
                .toList(),
          },
  );

  @override
  Future<bool> hasBluetoothPermission() async =>
      await _methods.invokeMethod<bool>('hasBluetoothPermission') ?? false;

  @override
  Future<void> requestBluetoothPermission() =>
      _methods.invokeMethod<void>('requestBluetoothPermission');

  @override
  Future<List<BluetoothAudioDevice>> connectedDevices() async =>
      _parse(await _methods.invokeMethod<List<Object?>>('connectedDevices'));

  @override
  Stream<List<BluetoothAudioDevice>> get devices =>
      _events.receiveBroadcastStream().map(_parse);

  static List<BluetoothAudioDevice> _parse(Object? raw) => [
    if (raw is List)
      for (final item in raw) ?BluetoothAudioDevice.fromMap(item),
  ];
}
