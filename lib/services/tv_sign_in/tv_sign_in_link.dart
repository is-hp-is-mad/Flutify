import 'dart:io';

import 'tv_sign_in_cipher.dart';

/// Where a TV waits for a sign-in, and the key for it.
///
/// As [page] it is in the QR code on the TV: any camera app opens that in a
/// browser. The page there ([TvSignInHost]) turns it into [uri], which opens
/// Flutify on the phone.
class TvSignInLink {
  static const String scheme = 'flutify-tv';

  final InternetAddress host;
  final int port;
  final TvSignInCipher cipher;

  const TvSignInLink({
    required this.host,
    required this.port,
    required this.cipher,
  });

  /// The key is behind the #, which browsers never send.
  String get page => 'http://${host.address}:$port/#${cipher.encoded}';

  String get uri => '$scheme://${host.address}:$port/${cipher.encoded}';

  /// Null for anything else, and for an address outside of the home network:
  /// a sign-in must not leave it, whoever made the link.
  static TvSignInLink? parse(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme != scheme || !uri.hasPort) return null;
    final host = InternetAddress.tryParse(uri.host);
    final cipher = TvSignInCipher.parse(uri.path.replaceFirst('/', ''));
    if (host == null || cipher == null || !isHomeAddress(host)) return null;
    return TvSignInLink(host: host, port: uri.port, cipher: cipher);
  }

  static bool isHomeAddress(InternetAddress address) {
    if (address.type != InternetAddressType.IPv4) return false;
    final b = address.rawAddress;
    return b[0] == 10 ||
        (b[0] == 172 && b[1] >= 16 && b[1] < 32) ||
        (b[0] == 192 && b[1] == 168) ||
        // Assigned by devices themselves, and by some phone hotspots
        (b[0] == 169 && b[1] == 254) ||
        (b[0] == 100 && b[1] >= 64 && b[1] < 128);
  }
}
