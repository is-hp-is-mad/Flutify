import 'dart:async';
import 'dart:io';

/// One authorization attempt. Embedded browsers can intercept the redirect
/// before any HTTP traffic. Chrome and other browsers use the same loopback.
class DesktopOAuthCallback {
  static final redirect = Uri.parse('http://127.0.0.1:8898/login');

  DesktopOAuthCallback(this.state);

  final String state;
  final _result = Completer<String?>();
  HttpServer? _server;

  Future<String?> get result => _result.future;
  bool get completed => _result.isCompleted;

  static bool matches(Uri uri) =>
      uri.scheme == redirect.scheme &&
      uri.userInfo.isEmpty &&
      uri.host == redirect.host &&
      uri.port == redirect.port &&
      uri.path == redirect.path &&
      !uri.hasFragment;

  /// Ignore unrelated requests and stale redirects, including errors for
  /// another state. Never treat an ambiguous response as a successful grant.
  bool accept(Uri uri) {
    if (completed || !matches(uri)) return false;
    final params = uri.queryParametersAll;
    final states = params['state'];
    if (states == null || states.length != 1 || states.single != state) {
      return false;
    }
    if (params.containsKey('error')) {
      cancel();
      return true;
    }
    final codes = params['code'];
    if (codes == null || codes.length != 1 || codes.single.isEmpty) {
      return false;
    }
    _result.complete(codes.single);
    return true;
  }

  Future<void> listen() async {
    final server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      redirect.port,
    );
    if (completed) {
      await server.close(force: true);
      return;
    }
    _server = server;
    server.listen((request) async {
      final accepted =
          request.method == 'GET' &&
          request.headers.host == redirect.host &&
          request.headers.port == redirect.port &&
          accept(request.requestedUri);
      request.response
        ..persistentConnection = false
        ..statusCode = accepted ? HttpStatus.ok : HttpStatus.badRequest
        ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
        ..write(
          accepted ? 'Return to Flutify.' : 'Invalid authorization callback.',
        );
      try {
        await request.response.close();
      } on IOException {
        // The WebView may already have closed after the redirect.
      }
    }, onError: (_) => cancel());
  }

  void cancel() {
    if (!completed) _result.complete(null);
  }

  Future<void> close() async {
    cancel();
    await _server?.close(force: true);
  }
}
