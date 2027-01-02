import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';

import '../platform/flutify_platform.dart';

const MethodChannel _ohosDeviceInfoChannel = MethodChannel(
  'flutify/device_info',
);

/// This device's "device name", for one-tap filling of the Connect device
/// name:
/// - Windows: the computer name (e.g. LAPTOP-XXXXXX);
/// - macOS: the computer name from System Settings (e.g.
///   `俊信的 MacBook Pro`), not the raw hostname;
/// - Android: manufacturer + model (e.g. Xiaomi 23127PN0CC); the system has
///   no readable user-defined name;
/// - iOS: the name the user gave it, or the model (e.g. iPhone 17e), since iOS
///   16 and later only tell apps "iPhone";
/// - HarmonyOS: marketName or brand + model from `@ohos.deviceInfo`;
/// - other platforms / read failure: the hostname, or an empty string if
///   that is unavailable too.
Future<String> localDeviceName() async {
  try {
    if (FlutifyPlatform.isOhos) {
      final name =
          (await _ohosDeviceInfoChannel.invokeMethod<String>(
            'getDeviceName',
          ))?.trim() ??
          '';
      if (name.isNotEmpty) return name;
    }
    final info = DeviceInfoPlugin();
    if (Platform.isWindows) return (await info.windowsInfo).computerName;
    if (Platform.isMacOS) {
      final name = (await info.macOsInfo).computerName.trim();
      if (name.isNotEmpty) return name;
    }
    if (Platform.isIOS) {
      final i = await info.iosInfo;
      final name = iosDeviceName(name: i.name, modelName: i.modelName);
      if (name.isNotEmpty) return name;
    }
    if (Platform.isAndroid) {
      final a = await info.androidInfo;
      final brand = a.manufacturer.trim();
      final model = a.model.trim();
      // Some models already start with the manufacturer name; avoid repeating
      // it
      return model.toLowerCase().startsWith(brand.toLowerCase()) ||
              brand.isEmpty
          ? model
          : '$brand $model';
    }
  } catch (_) {}
  try {
    final host = Platform.localHostname;
    return host == 'localhost' ? '' : host;
  } catch (_) {
    return '';
  }
}

/// Without this, an iPhone had no name at all and Connect listed it under the
/// fallback "Web Player", which could be any device.
@visibleForTesting
String iosDeviceName({required String name, required String modelName}) {
  final own = name.trim();
  final model = modelName.trim();
  const generic = {'iPhone', 'iPad', 'iPod touch', ''};
  // The plugin says "Unknown device" for models newer than itself
  if (!generic.contains(own) || model.isEmpty || model.startsWith('Unknown')) {
    return own;
  }
  return model;
}

/// This device's name, read and cached at startup for synchronous use as the
/// default Connect device name; empty before reading or on failure.
String cachedLocalDeviceName = '';

Future<void> loadLocalDeviceName() async {
  cachedLocalDeviceName = (await localDeviceName()).trim();
}
