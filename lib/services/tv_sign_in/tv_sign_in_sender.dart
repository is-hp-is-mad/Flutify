import 'dart:convert';
import 'dart:io';

import 'tv_sign_in_link.dart';

/// The TV was there but didn't take the sign-in: its page was closed or shows
/// a new code.
class TvSignInRefused implements Exception {
  const TvSignInRefused();
}

/// Hands this device's Web sign-in to the TV that shows [link].
///
/// Talks to it directly: the app's HTTP client would go through the network
/// proxy, which can't reach the home network.
Future<void> sendTvSignIn(TvSignInLink link, String spDc) async {
  const limit = Duration(seconds: 8);
  final body = link.cipher.seal(utf8.encode(jsonEncode({'spDc': spDc})));
  final socket = await Socket.connect(link.host, link.port, timeout: limit);
  try {
    socket
      ..write(
        'POST /sign-in HTTP/1.1\r\n'
        'Host: ${link.host.address}:${link.port}\r\n'
        'Content-Type: application/octet-stream\r\n'
        'Content-Length: ${body.length}\r\n'
        'Connection: close\r\n\r\n',
      )
      ..add(body);
    await socket.flush();
    final status = await socket
        .cast<List<int>>()
        .transform(latin1.decoder)
        .transform(const LineSplitter())
        .first
        .timeout(limit);
    if (status.split(' ').elementAtOrNull(1) != '200') {
      throw const TvSignInRefused();
    }
  } finally {
    socket.destroy();
  }
}
