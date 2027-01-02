import 'package:flutter/foundation.dart';

import '../../core/platform/flutify_platform.dart';
import '../../models/equalizer.dart';

/// A player whose sound passes through an equalizer.
///
/// - Windows, Linux: the browser page plays through Web Audio filters, which
///   also get the sound of protected songs there (eme_page_html.dart);
/// - Android: an audio processor of the native player (EqualizerProcessor.kt);
/// - Podcasts and files: a filter of libmpv, or the system's equalizer on
///   Android.
///
/// Not on macOS and iOS: songs are protected with FairPlay there, and WebKit
/// plays them without letting the page have the sound: Web Audio only gets
/// silence. HarmonyOS has no player for protected songs and none with filters.
abstract interface class EqualizerEngine {
  /// Null turns it off.
  Future<void> setEqualizer(EqualizerCurve? curve);

  /// Whether songs can have an equalizer on this platform.
  static bool get supported =>
      debugSupportedOverride ??
      (!kIsWeb &&
          !FlutifyPlatform.isOhos &&
          switch (defaultTargetPlatform) {
            TargetPlatform.windows ||
            TargetPlatform.linux ||
            TargetPlatform.android => true,
            _ => false,
          });

  @visibleForTesting
  static bool? debugSupportedOverride;
}
