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

/// Native capabilities for showing lyrics outside the app (Android, see
/// `LyricBridgePlugin.kt`). Tests can swap in a fake.
abstract class LyricBridgePlatform {
  Future<bool> isFlyme();

  /// Writes / clears (null) the Flyme status bar lyrics.
  Future<void> setTicker(String? text);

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
