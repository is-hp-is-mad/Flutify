import 'dart:io';

import 'package:flutter/services.dart';

import '../../core/platform/flutify_platform.dart';
import 'system_proxy.dart';

/// Wires up the macOS system proxy native channel (MethodChannel
/// `flutify/system_proxy`).
///
/// GUI apps don't inherit the shell's `http_proxy` environment variable, so on
/// macOS this must be called first for [SystemProxyReader] to read the
/// CFNetworkCopySystemProxySettings snapshot from "System Settings → Network →
/// Proxies" via the native side (macos/Runner/SystemProxyChannel.swift).
/// Must be called before ProxyHttpOverrides.install (the network proxy section
/// of main.dart).
void installMacOSSystemProxyReader() {
  if (!Platform.isMacOS) return;
  const channel = MethodChannel('flutify/system_proxy');
  SystemProxyReader.macOSSettingsReader = () async {
    try {
      return await channel.invokeMethod<Map<dynamic, dynamic>>(
        'getSystemProxySettings',
      );
    } on MissingPluginException {
      return null; // No native side (tests, old runner): use env vars
    } on PlatformException {
      return null;
    }
  };
}

/// Wires up the Windows system proxy native channel (MethodChannel
/// `flutify/system_proxy`).
///
/// Static proxies are still read from the registry by
/// [SystemProxyReader.parseRegQuery]; this adds the automatic configuration
/// (PAC / auto-detect) Dart can't do: browsers and WebView2 run it, while the
/// app previously could only treat it as direct.
/// Must be called before `ProxyHttpOverrides.install` (the network proxy
/// section of main.dart).
void installWindowsSystemProxyReader() {
  if (!Platform.isWindows) return;
  const channel = MethodChannel('flutify/system_proxy');
  SystemProxyReader.windowsAutoProxyReader = () async {
    try {
      return await channel.invokeMethod<bool>('autoProxyInfo') ?? false;
    } on MissingPluginException {
      return false; // No native side (tests, old runner): no auto config
    } on PlatformException {
      return false;
    }
  };
  SystemProxyReader.windowsProxyResolver = (String url) async {
    try {
      return await channel.invokeMethod<String>('resolveProxyForUrl', url) ??
          '';
    } on MissingPluginException {
      return '';
    } on PlatformException {
      return '';
    }
  };
}

/// Wires up the HarmonyOS system proxy native channel (MethodChannel
/// `flutify/system_proxy`).
///
/// The native side (`ohos/entry/src/main/ets/plugins/SystemProxyPlugin.ets`)
/// queries `@ohos.net.connection`'s `getDefaultHttpProxy()`.
void installOhosSystemProxyReader() {
  if (!FlutifyPlatform.isOhos) return;
  const channel = MethodChannel('flutify/system_proxy');
  SystemProxyReader.ohosSettingsReader = () async {
    try {
      return await channel.invokeMethod<Map<dynamic, dynamic>>(
        'getSystemProxy',
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  };
}
