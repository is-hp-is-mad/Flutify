import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Style for transparent system bars (status bar / gesture navigation bar).
///
/// [background] is the brightness of the content under the system bars: dark
/// background -> light icons, light background -> dark icons.
/// Usage:
/// `AnnotatedRegion<SystemUiOverlayStyle>(value: systemBarsStyle(...), child: ...)`.
SystemUiOverlayStyle systemBarsStyle(Brightness background) {
  final icons = background == Brightness.dark
      ? Brightness.light
      : Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: icons,
    // iOS uses statusBarBrightness for the "background" brightness, the
    // opposite of Android's icon brightness
    statusBarBrightness: background,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: icons,
    systemNavigationBarContrastEnforced: false,
  );
}
