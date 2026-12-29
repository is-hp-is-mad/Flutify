// Every request of the app starts from appHttpClient(), which negotiates
// HTTP/2. dart:io's own client only speaks HTTP/1.1, and so do the network
// stacks of ExoPlayer and libmpv, so a client created anywhere else quietly
// falls back to the old protocol.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Ways to send a request around the shared client.
final Map<String, RegExp> _bypasses = {
  'http.Client()': RegExp(r'\bhttp\.Client(\(|\.new\b)'),
  'http.get() and friends': RegExp(
    r'\bhttp\.(get|post|put|patch|delete|head|read|readBytes)\(',
  ),
  'IOClient': RegExp(r'\bIOClient\('),
  'HttpClient': RegExp(r'(?<![A-Za-z])HttpClient(\(|\.new\b)'),
  'Image.network / NetworkImage': RegExp(
    r'\bImage\.network\(|(?<![A-Za-z])NetworkImage\(',
  ),
  'AudioPlayer.setUrl / AudioSource.uri': RegExp(
    r'\.setUrl\(|\bAudioSource\.uri\(',
  ),
};

/// Files allowed to, and why.
const Map<String, String> _allowed = {
  'lib/services/network/http2_client.dart':
      'the shared client itself: the fallback inside it is HTTP/1.1',
  'lib/services/network/proxy_tunnel.dart':
      'WebSocket through the gateway, which starts as HTTP/1.1',
  'lib/services/eme/eme_loopback_server.dart':
      'asks the server on this device whether it is alive',
  'lib/services/watchfeed/preview_player.dart':
      'the player reads the clip itself only when the shared client could not',
};

void main() {
  test('requests go through the shared HTTP/2 client', () {
    final found = <String>[];
    final used = <String>{};
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final path = file.path.replaceAll(r'\', '/');
      if (path.startsWith('lib/src/')) continue;
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].trimLeft().startsWith('//')) continue;
        for (final MapEntry(key: name, value: pattern) in _bypasses.entries) {
          if (!pattern.hasMatch(lines[i])) continue;
          if (_allowed.containsKey(path)) {
            used.add(path);
          } else {
            found.add('$path:${i + 1}: $name');
          }
        }
      }
    }
    expect(
      found,
      isEmpty,
      reason: 'Use appHttpClient() (services/network/http2_client.dart).',
    );
    expect(
      _allowed.keys.toSet().difference(used),
      isEmpty,
      reason: 'Remove exceptions that are no longer needed.',
    );
  });
}
