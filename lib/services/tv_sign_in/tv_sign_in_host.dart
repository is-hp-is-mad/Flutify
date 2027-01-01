import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'tv_sign_in_cipher.dart';
import 'tv_sign_in_link.dart';

/// The words on the page that a phone's browser opens.
class TvSignInPageText {
  final String language;
  final String title;
  final String body;
  final String open;
  final String hint;

  /// For the browsers inside chat apps, which can't open other apps.
  final String otherBrowser;

  const TvSignInPageText({
    required this.language,
    required this.title,
    required this.body,
    required this.open,
    required this.hint,
    required this.otherBrowser,
  });
}

/// Waits on the TV for the sign-in of a phone in the same network, while the
/// page with the QR code is open.
class TvSignInHost {
  /// Names of networks that no phone can reach the TV through.
  static final RegExp _otherNetworks = RegExp(
    r'^(tun|tap|ppp|rmnet|docker|veth|br-|virbr|vmnet|p2p|dummy|wg|utun)',
    caseSensitive: false,
  );

  static const int _longest = 16 * 1024;

  final HttpServer _server;
  final TvSignInLink link;
  final TvSignInPageText text;
  final Completer<String> _spDc = Completer();

  TvSignInHost._(this._server, this.link, this.text) {
    _server.listen(
      (request) => unawaited(_handle(request)),
      onError: (Object e) => debugPrint('[TV] 手机登录服务出错: $e'),
    );
  }

  /// Completes with the phone's sp_dc.
  Future<String> get spDc => _spDc.future;

  /// Null when the TV has no address in a home network.
  static Future<TvSignInHost?> start(
    TvSignInPageText text, {
    @visibleForTesting InternetAddress? address,
  }) async {
    final host = address ?? await _homeAddress();
    if (host == null) return null;
    final server = await HttpServer.bind(host, 0);
    final link = TvSignInLink(
      host: host,
      port: server.port,
      cipher: TvSignInCipher.random(),
    );
    return TvSignInHost._(server, link, text);
  }

  static Future<InternetAddress?> _homeAddress() async {
    final found = <InternetAddress>[];
    for (final network in await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    )) {
      if (_otherNetworks.hasMatch(network.name)) continue;
      found.addAll(network.addresses.where(TvSignInLink.isHomeAddress));
    }
    // Self-assigned addresses only when there is no other
    found.sort((a, b) => _rank(a) - _rank(b));
    return found.firstOrNull;
  }

  static int _rank(InternetAddress address) => switch (address.rawAddress[0]) {
    192 || 10 || 172 => 0,
    _ => 1,
  };

  Future<void> close() async {
    await _server.close(force: true);
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    response.headers
      ..set(HttpHeaders.cacheControlHeader, 'no-store')
      ..set('X-Content-Type-Options', 'nosniff');
    try {
      switch ((request.method, request.uri.path)) {
        case ('GET', '/'):
          response.headers.contentType = ContentType.html;
          response.write(_page(text));
        case ('POST', '/sign-in'):
          response.statusCode = await _receive(request)
              ? HttpStatus.ok
              : HttpStatus.forbidden;
        default:
          response.statusCode = HttpStatus.notFound;
      }
    } catch (e) {
      debugPrint('[TV] 手机登录请求没处理成: $e');
      response.statusCode = HttpStatus.badRequest;
    }
    try {
      await response.close();
    } catch (_) {
      // The phone has already gone
    }
  }

  Future<bool> _receive(HttpRequest request) async {
    final bytes = BytesBuilder(copy: false);
    await for (final part in request.timeout(const Duration(seconds: 10))) {
      bytes.add(part);
      if (bytes.length > _longest) return false;
    }
    final plain = link.cipher.open(bytes.takeBytes());
    if (plain == null) return false;
    final data = jsonDecode(utf8.decode(plain));
    final spDc = data is Map ? data['spDc'] : null;
    if (spDc is! String || spDc.isEmpty || _spDc.isCompleted) return false;
    _spDc.complete(spDc);
    return true;
  }

  static String _page(TvSignInPageText text) {
    const escape = HtmlEscape();
    String e(String s) => escape.convert(s);
    return '''
<!DOCTYPE html>
<html lang="${e(text.language)}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Flutify</title>
<style>
body { margin: 0; min-height: 100vh; display: flex; align-items: center; justify-content: center;
  background: #121a16; color: #fff; font: 16px/1.6 system-ui, sans-serif; }
main { max-width: 22rem; padding: 2rem; text-align: center; }
h1 { font-size: 1.5rem; margin: 0 0 .5rem; }
p { color: #b8c4bd; margin: 0 0 1.5rem; }
a { display: block; padding: .9rem; border-radius: 2rem; background: #1ed760; color: #06210f;
  font-weight: 600; text-decoration: none; }
small { display: block; margin-top: 1.5rem; color: #8a978f; }
#other { display: none; color: #ffd479; }
</style>
</head>
<body><main>
<h1>${e(text.title)}</h1>
<p>${e(text.body)}</p>
<p id="other">${e(text.otherBrowser)}</p>
<a id="open" href="#">${e(text.open)}</a>
<small>${e(text.hint)}</small>
</main>
<script>
document.getElementById('open').href =
  '${TvSignInLink.scheme}://' + location.host + '/' + location.hash.slice(1);
if (/MicroMessenger|QQ\\/|Weibo|AlipayClient|DingTalk/i.test(navigator.userAgent))
  document.getElementById('other').style.display = 'block';
</script>
</body>
</html>
''';
  }
}
