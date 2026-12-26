import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;

import '../src/rust/frb_generated.dart';
import 'platform/flutify_platform.dart';

/// Load state of the Rust core (flutify_core).
///
/// If the Rust core fails to load at app startup, the process exits;
/// pure Dart unit test environments (where [initialize] is not called) keep
/// [ready] false.
class RustCore {
  RustCore._();

  static bool _ready = false;
  static bool get ready => _ready;

  /// [externalLibrary]: in tests, loads a locally built dynamic library
  /// (rust/flutify_core/target/release) to check that the Rust and pure Dart
  /// implementations match byte for byte.
  static Future<void> initialize({
    bool exitOnFailure = true,
    ExternalLibrary? externalLibrary,
  }) async {
    if (_ready) return;
    try {
      await RustLib.init(externalLibrary: externalLibrary ?? _bundledLibrary());
      _ready = true;
    } catch (e, st) {
      debugPrint('Rust 核心加载失败：$e\n$st');
      if (exitOnFailure) {
        exit(1);
      }
    }
  }

  /// Release builds only load the Rust library bundled with the app.
  ///
  /// On desktop, flutter_rust_bridge's default loader first looks in
  /// "current working directory / rust/flutify_core/target/release/" and also
  /// honors the FRB_DART_LOAD_EXTERNAL_LIBRARY_NATIVE_LIB_DIR environment
  /// variable. Handy during development, but in a release build that amounts
  /// to loading any DLL with the same name from the launch directory. Those
  /// two steps are skipped here; the rest matches the default load order.
  /// Debug / test builds keep the default.
  static ExternalLibrary? _bundledLibrary() {
    if (!kReleaseMode) return null;
    const stem = 'rust_lib_flutify';
    if (Platform.isWindows) {
      final dir = File(Platform.resolvedExecutable).parent.path;
      return ExternalLibrary.open('$dir${Platform.pathSeparator}$stem.dll');
    }
    if (Platform.isLinux || FlutifyPlatform.isOhos) {
      // Resolved by the dynamic linker via the executable's RPATH
      // ($ORIGIN/lib on Linux, libs/<abi> in the HAP on HarmonyOS)
      return ExternalLibrary.open('lib$stem.so');
    }
    if (Platform.isMacOS) {
      // The framework in .app/Contents/Frameworks (resolved via @rpath)
      try {
        return ExternalLibrary.open('rust_builder.framework/rust_builder');
      } catch (_) {
        return ExternalLibrary.open('$stem.framework/$stem');
      }
    }
    return null; // Android: the default loader only looks at lib$stem.so in the APK anyway
  }
}
