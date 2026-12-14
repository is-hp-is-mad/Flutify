import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/rust_core.dart';
import '../../src/rust/api/network.dart' as rust_net;
import '../../src/rust/api/protocol.dart' as rust;
import '../network/rust_route.dart';

/// Minimal transport abstraction for the long-lived dealer connection: it
/// only sends and receives text frames, so tests can swap in an in-memory
/// implementation.
abstract class DealerChannel {
  /// Received text frames; the stream ends when the connection closes and
  /// errors when it fails.
  Stream<String> get messages;

  void send(String text);

  Future<void> close();
}

/// Opens a dealer connection: [uri] already carries `access_token`, and
/// [headers] only holds handshake headers such as `User-Agent`.
typedef DealerConnector =
    Future<DealerChannel> Function(Uri uri, Map<String, String> headers);

/// Default implementation: dart:io WebSocket.
class WebSocketDealerChannel implements DealerChannel {
  final WebSocket _socket;

  WebSocketDealerChannel._(this._socket);

  static Future<DealerChannel> connect(
    Uri uri,
    Map<String, String> headers,
  ) async {
    final socket = await WebSocket.connect(uri.toString(), headers: headers);
    return WebSocketDealerChannel._(socket);
  }

  /// The dealer only sends text frames; if a binary frame does arrive, decode
  /// it as UTF-8 and let the JSON parsing above decide.
  @override
  Stream<String> get messages => _socket.map(
    (data) => data is String ? data : utf8.decode(data as List<int>),
  );

  @override
  void send(String text) => _socket.add(text);

  @override
  Future<void> close() => _socket.close();
}

/// Rust WebSocket (tokio-tungstenite + rustls). Used for direct connections,
/// through a proxy (HTTP CONNECT / SOCKS5 tunnel) or through a gateway
/// (connecting to the rewritten gateway address with the gateway headers).
/// Falls back to the dart:io [WebSocketDealerChannel] when the gateway config
/// is invalid or the Rust handshake fails to connect (connect / proxy / TLS
/// failure). A handshake rejected by the server (e.g. expired token) is not
/// retried.
class RustDealerChannel implements DealerChannel {
  final int _id;
  final Stream<String> _messages;
  final StreamSubscription<rust_net.WebSocketEvent> _subscription;
  final Completer<void> _closed;

  RustDealerChannel._(
    this._id,
    this._messages,
    this._subscription,
    this._closed,
  );

  static int _nextId = 1;

  /// Handshake timeout (same order of magnitude as dart:io's default connect
  /// timeout).
  static const Duration handshakeTimeout = Duration(seconds: 30);

  static Future<DealerChannel> connect(
    Uri uri,
    Map<String, String> headers,
  ) async {
    final route = RustCore.ready ? await rustRouteFor(uri) : null;
    if (route == null) return WebSocketDealerChannel.connect(uri, headers);
    final id = _nextId++;
    final messages = StreamController<String>();
    final opened = Completer<void>();
    final closed = Completer<void>();
    void finish() {
      if (!messages.isClosed) unawaited(messages.close());
      if (!closed.isCompleted) closed.complete();
    }

    late final StreamSubscription<rust_net.WebSocketEvent> subscription;
    subscription = rust_net
        .websocketConnect(
          id: id,
          proxy: route.proxy,
          url: route.url.toString(),
          headers: [
            for (final h in route.mergeHeaders(headers).entries)
              rust.HttpHeaderEntry(name: h.key, value: h.value),
          ],
        )
        .listen(
          (e) {
            switch (e.kind) {
              case 0: // Connected
                if (!opened.isCompleted) opened.complete();
              case 1: // Text frame
                if (!messages.isClosed) messages.add(e.text);
              case 2: // Closed
                finish();
              case 3: // Error
                if (!opened.isCompleted) {
                  opened.completeError(_HandshakeError(e.text));
                } else {
                  if (!messages.isClosed) {
                    messages.addError(
                      WebSocketException(
                        e.text.replaceFirst(RegExp('^[a-z]+:'), ''),
                      ),
                    );
                  }
                  finish();
                }
            }
          },
          onDone: () {
            if (!opened.isCompleted) {
              opened.completeError(const _HandshakeError('connect:连接意外结束'));
            }
            finish();
          },
        );
    try {
      await opened.future.timeout(handshakeTimeout);
    } catch (e) {
      await subscription.cancel();
      finish();
      if (e is _HandshakeError && !e.message.startsWith('connect:')) {
        throw WebSocketException(
          e.message.replaceFirst(RegExp('^[a-z]+:'), ''),
        );
      }
      // Connect / TLS / timeout: the Rust path didn't connect, so try again
      // with dart:io
      debugPrint('[dealer] Rust WebSocket 未连上，改用 dart:io：$e');
      return WebSocketDealerChannel.connect(uri, headers);
    }
    return RustDealerChannel._(id, messages.stream, subscription, closed);
  }

  @override
  Stream<String> get messages => _messages;

  @override
  void send(String text) {
    try {
      rust_net.websocketSend(id: _id, text: text);
    } catch (e) {
      throw const WebSocketException('WebSocket 已关闭');
    }
  }

  @override
  Future<void> close() async {
    rust_net.websocketClose(id: _id);
    // Wait for the Rust side to confirm the close; don't wait forever if the
    // peer never sends a Close frame
    await _closed.future.timeout(const Duration(seconds: 5), onTimeout: () {});
    await _subscription.cancel();
  }
}

class _HandshakeError implements Exception {
  final String message;
  const _HandshakeError(this.message);

  @override
  String toString() => message;
}
