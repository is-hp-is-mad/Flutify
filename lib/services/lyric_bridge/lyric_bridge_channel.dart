import 'dart:async';

import 'package:flutter/services.dart';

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

/// What the live lyrics notification shows (Android 16+).
class LiveLyrics {
  final String trackId;

  /// "Title - artist".
  final String song;

  /// The current line; the song again while nothing is sung.
  final String line;
  final String translation;

  /// The piece being sung, for the status bar chip. Empty shows the icon only.
  final String chip;

  /// Takes the notification away on its own if nothing new arrives by then,
  /// so that it doesn't stay behind when the app is killed.
  final Duration timeout;

  const LiveLyrics({
    required this.trackId,
    required this.song,
    required this.line,
    this.translation = '',
    this.chip = '',
    required this.timeout,
  });

  bool sameText(LiveLyrics? other) =>
      other != null &&
      other.trackId == trackId &&
      other.song == song &&
      other.line == line &&
      other.translation == translation &&
      other.chip == chip;
}

/// Whether this phone can show live lyrics.
enum LiveLyricsStatus {
  /// Below Android 16.
  unsupported,

  /// Notifications are off, or live notifications are, in system settings.
  blocked,
  ready,
}

/// Native capabilities for showing lyrics outside the app (Android, see
/// `LyricBridgePlugin.kt`). Tests can swap in a fake.
abstract class LyricBridgePlatform {
  Future<bool> isFlyme();

  /// Writes / clears (null) the Flyme status bar lyrics.
  Future<void> setTicker(String? text);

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
  Future<bool> isFlyme() async =>
      await _methods.invokeMethod<bool>('isFlyme') ?? false;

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
            'line': lyrics.line,
            'translation': lyrics.translation,
            'chip': lyrics.chip,
            'timeoutMs': lyrics.timeout.inMilliseconds,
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
