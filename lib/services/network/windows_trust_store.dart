import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Dart uses bundled roots on Windows, while WebView2 uses Windows trust.
/// Add system-trusted roots before creating clients; never bypass TLS checks.
class WindowsTrustStore {
  static const channel = MethodChannel('flutify/windows_trust_store');

  static Future<void> initialize() async {
    if (!Platform.isWindows) return;
    await loadInto(SecurityContext.defaultContext);
  }

  static final Set<String> _asked = {};

  /// Lets Windows judge a certificate rejected during the handshake once more:
  /// if the system trusts the chain, its root certificate is added to
  /// [context].
  ///
  /// Windows downloads root certificates on demand, so [initialize] only sees
  /// the ones this machine has already used; the missing one (Starfield G2 in
  /// issue #53) makes every Spotify request fail its handshake, while browsers
  /// / WebView2 on the same machine work fine. This doesn't let the current
  /// connection through (the handshake callback must return synchronously);
  /// once the root is added, a retry succeeds.
  /// Returns whether a new root was added; each certificate is asked about only
  /// once.
  static Future<bool> learnRootFor(
    X509Certificate certificate, {
    SecurityContext? context,
  }) async {
    if (!Platform.isWindows && context == null) return false;
    if (!_asked.add(base64Encode(certificate.sha1))) return false;
    try {
      final root = await channel.invokeMethod<Uint8List>(
        'rootFor',
        certificate.der,
      );
      if (root == null || root.isEmpty) {
        debugPrint('[TLS] Windows 也不信任这条证书链，保持拒绝');
        return false;
      }
      final pem =
          '-----BEGIN CERTIFICATE-----\n'
          '${base64Encode(root)}\n-----END CERTIFICATE-----\n';
      (context ?? SecurityContext.defaultContext).setTrustedCertificatesBytes(
        utf8.encode(pem),
      );
      debugPrint('[TLS] 已从 Windows 补入一个根证书，重试即可连接');
      return true;
    } on TlsException {
      debugPrint('[TLS] Windows 给出的根证书无法导入');
    } on PlatformException catch (e) {
      debugPrint('[TLS] 查询 Windows 证书链失败（${e.code}）');
    } on MissingPluginException {
      // Older runners / test environments don't have this method
    }
    return false;
  }

  @visibleForTesting
  static void resetLearned() => _asked.clear();

  @visibleForTesting
  static Future<int> loadInto(SecurityContext context) async {
    var loaded = 0;
    try {
      final certificates = await channel.invokeListMethod<Uint8List>('roots');
      for (final der in certificates ?? <Uint8List>[]) {
        try {
          final pem =
              '-----BEGIN CERTIFICATE-----\n'
              '${base64Encode(der)}\n-----END CERTIFICATE-----\n';
          context.setTrustedCertificatesBytes(utf8.encode(pem));
          loaded++;
        } on TlsException {
          // An unsupported system certificate must not discard the other roots.
          debugPrint('[TLS] Skipped an unsupported Windows root certificate');
        }
      }
      debugPrint('[TLS] Loaded $loaded Windows root certificates');
    } on PlatformException catch (e) {
      debugPrint(
        '[TLS] Windows roots unavailable (${e.code}); using Dart roots',
      );
    } on MissingPluginException {
      debugPrint('[TLS] Windows trust channel unavailable; using Dart roots');
    }
    return loaded;
  }
}
