import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/utils/file_log.dart';

/// Snapshot of Android's user-accessible log and debug-audio storage state.
class AndroidLogStorageInfo {
  final bool hasPermission;
  final String publicLogPath;
  final String publicDebugOggPath;
  final String fallbackLogPath;
  final String fallbackDebugOggPath;
  final String activeLogPath;
  final String activeDebugOggPath;

  const AndroidLogStorageInfo({
    required this.hasPermission,
    required this.publicLogPath,
    required this.publicDebugOggPath,
    required this.fallbackLogPath,
    required this.fallbackDebugOggPath,
    required this.activeLogPath,
    required this.activeDebugOggPath,
  });

  factory AndroidLogStorageInfo.fromMap(Map<Object?, Object?> map) =>
      AndroidLogStorageInfo(
        hasPermission: map['hasPermission'] == true,
        publicLogPath: map['publicLogPath'] as String? ?? '',
        publicDebugOggPath: map['publicDebugOggPath'] as String? ?? '',
        fallbackLogPath: map['fallbackLogPath'] as String? ?? '',
        fallbackDebugOggPath: map['fallbackDebugOggPath'] as String? ?? '',
        activeLogPath: map['activeLogPath'] as String? ?? '',
        activeDebugOggPath: map['activeDebugOggPath'] as String? ?? '',
      );
}

/// Manages Android's user-accessible log directory (`Download/Flutify/logs`
/// when storage permission is granted, falling back to the app's external
/// files directory `Android/data/<pkg>/files/logs`).
class AndroidLogStorage {
  AndroidLogStorage._();

  static const MethodChannel _channel = MethodChannel(
    'com.flutify/log_storage',
  );

  static AndroidLogStorageInfo? _cached;

  static AndroidLogStorageInfo? get cachedInfo => _cached;

  /// Queries Android for the preferred log/debug paths and migrates [file_log]
  /// away from the hidden cache directory as soon as possible.
  static Future<AndroidLogStorageInfo?> refreshAndApply() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'getLogStorageInfo',
      );
      if (raw == null) return null;
      final info = AndroidLogStorageInfo.fromMap(raw);
      _cached = info;
      final target = info.activeLogPath;
      if (target.isNotEmpty) {
        final switched = await setLogDirectory(Directory(target));
        if (!switched && info.fallbackLogPath.isNotEmpty) {
          await setLogDirectory(Directory(info.fallbackLogPath));
        }
      }
      return info;
    } catch (_) {
      return null;
    }
  }

  /// Opens the Android permission prompt / system settings page for saving
  /// logs to `Download/Flutify/logs/`. Always show a clear rationale dialog
  /// before calling this.
  static Future<void> requestStoragePermission() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('requestStoragePermission');
    } catch (_) {}
  }

  /// Returns the current directory where debug `.ogg` exports should be saved.
  static Directory resolveDebugOggDirectory(String fallbackCacheRoot) {
    if (!kIsWeb && Platform.isAndroid) {
      final info = _cached;
      if (info != null && info.activeDebugOggPath.isNotEmpty) {
        return Directory(info.activeDebugOggPath);
      }
    }
    return Directory('$fallbackCacheRoot${Platform.pathSeparator}debug_ogg');
  }
}
