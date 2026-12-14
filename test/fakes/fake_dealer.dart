import 'dart:async';
import 'dart:convert';

import 'package:flutify_app/services/connect/dealer_client.dart';

/// In-memory dealer channel: tests push server messages manually and observe
/// the frames the client sends.
class FakeDealerChannel implements DealerChannel {
  final StreamController<String> _incoming = StreamController<String>();
  final List<String> sent = [];
  final bool autoPong;
  bool closed = false;

  FakeDealerChannel({this.autoPong = true});

  @override
  Stream<String> get messages => _incoming.stream;

  @override
  void send(String text) {
    sent.add(text);
    if (autoPong && text.contains('"ping"')) push(jsonEncode({'type': 'pong'}));
  }

  @override
  Future<void> close() async {
    closed = true;
    // Don't await: close's Future never completes when nobody is listening
    unawaited(_incoming.close());
  }

  int get pingCount => sent.where((s) => s.contains('"ping"')).length;

  /// The server pushes one raw text frame.
  void push(String text) {
    if (!_incoming.isClosed) _incoming.add(text);
  }

  /// The first message the server pushes after connecting, carrying the
  /// connection id.
  void pushConnectionId(String id) => push(
    jsonEncode({
      'type': 'message',
      'uri': 'hm://pusher/v1/connections/synthetic-path',
      'headers': {'Spotify-Connection-Id': id},
    }),
  );

  /// The server pushes a message with a JSON object payload.
  void pushJson(String uri, Map<String, Object?> payload) => push(
    jsonEncode({
      'type': 'message',
      'uri': uri,
      'headers': {'content-type': 'application/json'},
      'payloads': [payload],
    }),
  );

  /// Simulates the server closing the connection.
  void drop() => unawaited(_incoming.close());
}

/// Fake dealer server: creates a new channel per connection and issues
/// connection ids in sequence (`conn-id-1`, `conn-id-2`, ...).
class FakeDealerServer {
  final List<FakeDealerChannel> channels = [];
  final List<Uri> uris = [];
  final List<Map<String, String>> handshakeHeaders = [];
  final bool autoPong;

  /// When true, push the connection id right after connecting.
  bool sendConnectionId = true;

  /// When true, connections fail outright (simulating an unreachable
  /// network).
  bool failConnect = false;

  /// Time of each connection attempt, used to check backoff intervals.
  final List<DateTime> attemptTimes = [];

  FakeDealerServer({this.autoPong = true});

  Future<DealerChannel> connect(Uri uri, Map<String, String> headers) async {
    attemptTimes.add(DateTime.now());
    if (failConnect) throw StateError('network unreachable');
    uris.add(uri);
    handshakeHeaders.add(headers);
    final channel = FakeDealerChannel(autoPong: autoPong);
    channels.add(channel);
    if (sendConnectionId) {
      channel.pushConnectionId('conn-id-${channels.length}');
    }
    return channel;
  }
}

/// Polls until the condition holds (timings in tests are short, so polling
/// is more reliable than a fixed sleep).
Future<void> until(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) throw TimeoutException('等待条件超时');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}
