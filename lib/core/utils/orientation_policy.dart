import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Screen orientation policy: phones are locked to portrait; tablets and
/// desktop are unrestricted.
///
/// A physical shortest side (logical pixels) < 600 counts as a phone,
/// matching Material's compact window breakpoint; tablets rotate freely, and
/// calls have no effect on desktop.
class OrientationPolicy {
  OrientationPolicy._();

  static const double _phoneShortestSide = 600;

  /// Returning `false` means it cannot be decided yet: during a background
  /// launch the engine has no UI and the size is 0, so a tablet must not be
  /// locked to portrait as a phone; call again once the UI is up (see
  /// SystemUiSetup).
  static Future<bool> apply() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return true;
    final views = PlatformDispatcher.instance.views;
    if (views.isEmpty) return false;
    final view = views.first;
    if (view.physicalSize.isEmpty || view.devicePixelRatio <= 0) return false;
    final logical = view.physicalSize / view.devicePixelRatio;
    if (logical.shortestSide >= _phoneShortestSide) return true;
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
    ]);
    return true;
  }
}
