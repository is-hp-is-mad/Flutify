import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Android: what depends on the system version. Native side:
/// `AndroidFeaturesPlugin.kt`.
class AndroidFeatures {
  static const MethodChannel _channel = MethodChannel(
    'flutify/android_features',
  );

  /// The first version that reports the back gesture while it is held.
  static const int backPreviewSdk = 34;

  /// The first version where an app may offer its quick settings tile itself.
  static const int addTileSdk = 33;

  /// API level; 0 until the system has answered.
  final ValueNotifier<int> sdk = ValueNotifier(0);

  AndroidFeatures() {
    unawaited(_loadSdk());
  }

  static bool get supported => !kIsWeb && Platform.isAndroid;

  Future<void> _loadSdk() async {
    try {
      sdk.value = await _channel.invokeMethod<int>('sdk') ?? 0;
    } on MissingPluginException {
      // Tests
    } on PlatformException catch (e) {
      debugPrint('[android-features] 读不到系统版本：${e.message}');
    }
  }

  /// Has the system ask whether to add the quick settings tile.
  Future<AddTileResult> addTile() async {
    try {
      final result = await _channel.invokeMethod<String>('addTile');
      return AddTileResult.values.asNameMap()[result] ?? AddTileResult.failed;
    } on MissingPluginException {
      return AddTileResult.failed;
    } on PlatformException {
      return AddTileResult.failed;
    }
  }
}

enum AddTileResult {
  added,

  /// It was there already.
  present,

  /// The person said no.
  declined,
  failed,
}
