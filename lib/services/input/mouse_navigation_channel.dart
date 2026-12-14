import 'dart:io';

import 'package:flutter/services.dart';

/// Native channel for macOS mouse side-button forward / back (MethodChannel
/// `flutify/mouse_navigation`).
///
/// Drivers like Logi Options+ send the MX series side buttons as a "page
/// swipe" (NSEventTypeSwipe), which the Flutter engine doesn't handle (for
/// the native side see MouseNavigationChannel in
/// macos/Runner/MainFlutterWindow.swift); the native side listens for them
/// and pushes `back` / `forward` over this channel, and a callback injected
/// by the caller drives the navigation history.
void installMacOSMouseNavigation({
  VoidCallback? onBack,
  VoidCallback? onForward,
}) {
  if (!Platform.isMacOS) return;
  const channel = MethodChannel('flutify/mouse_navigation');
  channel.setMethodCallHandler((call) async {
    switch (call.method) {
      case 'back':
        onBack?.call();
      case 'forward':
        onForward?.call();
    }
    return null;
  });
}
