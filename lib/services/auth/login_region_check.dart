import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../core/platform/flutify_platform.dart';
import '../network/network_proxy.dart';

/// Result of the network egress region check before sign-in.
@immutable
class LoginRegion {
  const LoginRegion(this.code);

  /// Could not be detected (no network, every endpoint failed, test
  /// environment, platform without an embedded WebView).
  const LoginRegion.unknown() : code = null;

  /// Two-letter uppercase country / region code; null if not detected.
  final String? code;

  bool get detected => code != null;

  /// Egress is in mainland China (loc=CN). Hong Kong HK, Macau MO and Taiwan
  /// TW do not count.
  bool get isMainlandChina => code == 'CN';
}

/// Extracts `loc=XX` from the text of Cloudflare's `/cdn-cgi/trace`; returns
/// null if not found.
String? parseTraceCountry(String? text) {
  if (text == null) return null;
  final match = RegExp(
    r'^loc=([A-Za-z]{2})\s*$',
    multiLine: true,
  ).firstMatch(text);
  return match?.group(1)?.toUpperCase();
}

typedef LoginRegionProbe = Future<LoginRegion> Function();

/// Confirms the country / region of the current network egress before the
/// sign-in page loads.
///
/// The check runs **inside a WebView**: a headless WebView opens Cloudflare's
/// trace page and a script in the page reads the text. That way the request
/// takes exactly the same network path as the sign-in page (system proxy /
/// VPN / Android network access control) rather than Dart's HttpClient; when
/// the two egress differently, the Dart-side result would be inaccurate or
/// even blocked by the system.
///
/// Any failure (timeout, plugin unavailable, page fails to open) is treated
/// as "unknown" and does not block sign-in.
class LoginRegionCheck {
  LoginRegionCheck._();

  /// Whether the user asked to skip the check for this launch (in memory
  /// only; the check comes back after a restart).
  ///
  /// The sign-in page and the playback side share this flag: if the user
  /// picks "Skip for this launch" in either place, neither checks again.
  /// Two entry points reaching different conclusions within one launch would
  /// only confuse people more.
  static bool _skippedThisRun = false;

  static bool get skippedThisRun => _skippedThisRun;

  /// Records "don't check again for this launch". Returns false if it was
  /// already skipped for this launch.
  static bool skipForThisRun() {
    final first = !_skippedThisRun;
    _skippedThisRun = true;
    return first;
  }

  /// For tests: restores the initial "not skipped yet" state.
  @visibleForTesting
  static void resetForTest() => _skippedThisRun = false;

  /// Tries each in turn and takes the first result that reads a country
  /// code.
  static const List<String> endpoints = [
    'https://www.cloudflare.com/cdn-cgi/trace',
    'https://cloudflare.com/cdn-cgi/trace',
    'https://1.1.1.1/cdn-cgi/trace',
  ];

  /// Script run inside the page: returns the trace text (the browser wraps
  /// text/plain pages in a `<pre>`).
  static const String readPageScript =
      "(document.body ? document.body.innerText : '') || "
      "(document.documentElement ? document.documentElement.innerText : '') || ''";

  static Future<LoginRegion> detect({
    WebViewEnvironment? environment,
    List<String> urls = endpoints,
    Duration perEndpoint = const Duration(seconds: 8),
  }) async {
    if (FlutifyPlatform.isTest) {
      return const LoginRegion.unknown();
    }
    // The user already chose "Skip for this launch": spare the cost of a
    // headless WebView.
    if (_skippedThisRun) return const LoginRegion.unknown();

    // Try the fast HTTP probe first (no connection pool cache, goes through
    // the current system proxy or directly; a direct connection from the
    // mainland reads loc=CN in under 150ms).
    try {
      final code = await NetworkProxy.instance.probeCurrentCountry();
      if (code != null) return LoginRegion(code);
    } catch (_) {}

    if (!FlutifyPlatform.supportsInAppWebView) {
      return const LoginRegion.unknown();
    }
    for (final url in urls) {
      final code = await _probe(url, environment, perEndpoint);
      if (code != null) return LoginRegion(code);
    }
    return const LoginRegion.unknown();
  }

  static Future<String?> _probe(
    String url,
    WebViewEnvironment? environment,
    Duration timeout,
  ) async {
    final result = Completer<String?>();
    void finish(String? value) {
      if (!result.isCompleted) result.complete(value);
    }

    HeadlessInAppWebView? view;
    try {
      view = HeadlessInAppWebView(
        // Share the same environment as the sign-in page: one user data
        // directory allows only one WebView2 environment instance.
        webViewEnvironment: environment,
        initialUrlRequest: URLRequest(url: WebUri(url)),
        initialSettings: InAppWebViewSettings(
          cacheEnabled: false,
          clearCache: true,
        ),
        onLoadStop: (controller, _) async {
          if (result.isCompleted) return;
          try {
            final text = await controller.evaluateJavascript(
              source: readPageScript,
            );
            finish(parseTraceCountry(text?.toString()));
          } catch (_) {
            finish(null);
          }
        },
        onReceivedError: (_, request, _) {
          // Only a main-page failure counts as this endpoint failing;
          // subresource failures (e.g. favicon) do not matter.
          if (request.isForMainFrame == false) return;
          finish(null);
        },
      );
      await view.run();
      return await result.future.timeout(timeout, onTimeout: () => null);
    } catch (e) {
      debugPrint('[login-region] $url 检测失败: $e');
      return null;
    } finally {
      try {
        await view?.dispose();
      } catch (_) {}
    }
  }
}
