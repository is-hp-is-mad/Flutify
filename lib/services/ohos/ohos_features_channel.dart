import 'dart:async';

import 'package:flutter/services.dart';

/// A feature that only HarmonyOS has and that needs a certain system version
/// or device. The names are what `OhosFeaturesPlugin.ets` reports.
enum OhosFeature {
  /// Which hand holds the phone (API 20, phones with the system's own
  /// one-hand switch).
  holdingHand,

  /// Lyrics in the system's playback controls (every supported version).
  controlCenterLyrics,

  /// The system's floating lyrics (API 23).
  desktopLyrics,

  /// Whether the phone stands on a table (API 18).
  standMode,

  /// Moving the current track to another device (every supported version).
  continuation,
}

/// What another device handed over: a `PlaybackSession` as JSON, with the
/// position at the moment it left.
typedef OhosHandover = ({String session, Duration position, bool playing});

/// Native side of the HarmonyOS features. Tests can swap in a fake.
abstract class OhosFeaturesPlatform {
  /// What this device and system version can do. A feature that is missing
  /// here must stay off.
  Future<Set<OhosFeature>> supported();

  /// Starts or stops watching the holding hand; returns whether the system
  /// accepted.
  Future<bool> watchHoldingHand(bool enabled);

  /// Starts or stops watching the stand; returns whether the system accepted.
  Future<bool> watchStand(bool enabled);

  /// LRC text for the system to show with [trackId]; null for none.
  Future<void> setLyrics(String trackId, String? lrc);

  /// Shows or removes the system's floating lyrics.
  Future<void> setDesktopLyrics(bool enabled);

  /// What the system may move to another device; null when there is nothing
  /// to move.
  Future<void> setHandover(String? session);

  /// The handover that started this app or arrived since, once.
  Future<OhosHandover?> takeHandover();

  /// `HoldingHandStatus` of the system: 0 not held, 1 left, 2 right, 3 both,
  /// 16 unknown.
  set onHoldingHand(void Function(int status)? callback);
  set onStand(void Function(bool standing)? callback);

  /// A handover arrived while the app was running.
  set onHandover(void Function()? callback);

  /// The track was moved to another device.
  set onHandedOver(void Function()? callback);
}

/// Implemented in `ohos/entry/src/main/ets/plugins/OhosFeaturesPlugin.ets`.
///
/// Every call is safe on a build or system without the native part: it
/// answers "not available" instead of throwing.
class MethodChannelOhosFeatures implements OhosFeaturesPlatform {
  static const channel = MethodChannel('flutify/ohos_features');

  MethodChannelOhosFeatures() {
    channel.setMethodCallHandler(_onCall);
  }

  void Function(int status)? _onHoldingHand;
  void Function(bool standing)? _onStand;
  void Function()? _onHandover;
  void Function()? _onHandedOver;

  @override
  set onHoldingHand(void Function(int status)? callback) =>
      _onHoldingHand = callback;
  @override
  set onStand(void Function(bool standing)? callback) => _onStand = callback;
  @override
  set onHandover(void Function()? callback) => _onHandover = callback;
  @override
  set onHandedOver(void Function()? callback) => _onHandedOver = callback;

  Future<void> _onCall(MethodCall call) async {
    final argument = call.arguments;
    switch (call.method) {
      case 'holdingHand':
        if (argument is int) _onHoldingHand?.call(argument);
      case 'stand':
        if (argument is bool) _onStand?.call(argument);
      case 'handover':
        _onHandover?.call();
      case 'handedOver':
        _onHandedOver?.call();
    }
  }

  static Future<T?> _invoke<T>(String method, [Object? argument]) async {
    try {
      return await channel.invokeMethod<T>(method, argument);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<Set<OhosFeature>> supported() async {
    final names = await _invoke<List<Object?>>('supported') ?? const [];
    return {
      for (final feature in OhosFeature.values)
        if (names.contains(feature.name)) feature,
    };
  }

  @override
  Future<bool> watchHoldingHand(bool enabled) async =>
      await _invoke<bool>('watchHoldingHand', enabled) ?? false;

  @override
  Future<bool> watchStand(bool enabled) async =>
      await _invoke<bool>('watchStand', enabled) ?? false;

  @override
  Future<void> setLyrics(String trackId, String? lrc) =>
      _invoke<void>('setLyrics', {'id': trackId, 'lrc': lrc ?? ''});

  @override
  Future<void> setDesktopLyrics(bool enabled) =>
      _invoke<void>('setDesktopLyrics', enabled);

  @override
  Future<void> setHandover(String? session) =>
      _invoke<void>('setHandover', session ?? '');

  @override
  Future<OhosHandover?> takeHandover() async {
    final raw = await _invoke<Map<Object?, Object?>>('takeHandover');
    final session = raw?['session'];
    if (raw == null || session is! String || session.isEmpty) return null;
    final position = raw['positionMs'];
    return (
      session: session,
      position: Duration(milliseconds: position is num ? position.round() : 0),
      playing: raw['playing'] == true,
    );
  }
}
