import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../platform/flutify_platform.dart';
import '../platform/tv_mode.dart';

/// Screen orientation policy: phones are locked to portrait; tablets, TVs and
/// desktop are unrestricted.
///
/// A physical shortest side (logical pixels) < 600 counts as a phone,
/// matching Material's compact window breakpoint; tablets rotate freely, and
/// calls have no effect on desktop.
class OrientationPolicy {
  OrientationPolicy._();

  static const double _phoneShortestSide = 600;

  static bool _landscape = false;

  /// A page currently holds the screen in landscape (see [setLandscape]).
  static bool get landscape => _landscape;

  static const List<DeviceOrientation> _landscapeOrientations = [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ];

  /// Holds the screen in landscape, also on phones, until called with false.
  /// Only takes effect with the next [apply].
  static void setLandscape(bool on) => _landscape = on;

  /// Returning `false` means it cannot be decided yet: during a background
  /// launch the engine has no UI and the size is 0, so a tablet must not be
  /// locked to portrait as a phone; call again once the UI is up (see
  /// SystemUiSetup).
  static Future<bool> apply() async {
    if (!FlutifyPlatform.isMobile) return true;
    await TvMode.initialize();
    if (TvMode.isActive) {
      // A TV is as small as a phone in logical pixels
      await SystemChrome.setPreferredOrientations(const []);
      return true;
    }
    if (_landscape) {
      await SystemChrome.setPreferredOrientations(_landscapeOrientations);
      return true;
    }
    final views = PlatformDispatcher.instance.views;
    if (views.isEmpty) return false;
    final view = views.first;
    if (view.physicalSize.isEmpty || view.devicePixelRatio <= 0) return false;
    final logical = view.physicalSize / view.devicePixelRatio;
    if (logical.shortestSide >= _phoneShortestSide) {
      // Lifts an earlier landscape lock; tablets have no other.
      await SystemChrome.setPreferredOrientations(const []);
      return true;
    }
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
    ]);
    return true;
  }
}
