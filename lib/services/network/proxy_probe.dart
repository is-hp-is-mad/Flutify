import 'package:http/http.dart' as http;

import 'http2_client.dart';

/// Settings "Test connection": requests the Spotify access point list once
/// under the current proxy policy and returns the elapsed time.
///
/// The request goes through the global [HttpOverrides], exactly the same path
/// as other requests in the app; on failure the original exception is thrown.
class ProxyProbe {
  ProxyProbe._();

  static final Uri target = Uri.parse(
    'https://apresolve.spotify.com/?type=accesspoint',
  );

  static Future<Duration> run({
    http.Client? client,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final c = client ?? appHttpClient();
    final watch = Stopwatch()..start();
    try {
      final response = await c.get(target).timeout(timeout);
      if (response.statusCode >= 400) {
        throw http.ClientException('HTTP ${response.statusCode}', target);
      }
      return watch.elapsed;
    } finally {
      if (client == null) c.close();
    }
  }
}
