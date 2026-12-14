import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../models/proxy_mode.dart';
import 'network_proxy.dart';
import 'proxy_endpoint.dart';

/// AP only needs byte writes/flush/close; its stream can be TCP or binary WS.
class TunnelSocket {
  final Socket? tcpSocket;
  final void Function(List<int>) add;
  final Future<void> Function() flush;
  final void Function() destroy;
  TunnelSocket({
    this.tcpSocket,
    required this.add,
    required this.flush,
    required this.destroy,
  });
  factory TunnelSocket.tcp(Socket socket) => TunnelSocket(
    tcpSocket: socket,
    add: socket.add,
    flush: socket.flush,
    destroy: socket.destroy,
  );
}

/// Opens a raw TCP connection via [NetworkProxy] (the access point protocol
/// isn't HTTP, so it can't go through HttpClient).
///
/// When a proxy is needed, sends `CONNECT host:port` to the HTTP proxy; after a
/// 200 the connection is a transparent tunnel to the target. SOCKS5 proxies
/// use our own handshake (dart:io doesn't support SOCKS). When the manual
/// proxy has a username / password, `Proxy-Authorization: Basic …` is sent with
/// CONNECT.
/// The returned [input] is the data after the tunnel is up (bytes after the
/// proxy's response headers); for direct connections it's the socket itself.
/// The socket is a single-subscription stream that was already subscribed to
/// while reading the response headers, so callers must read [input] instead.
class ProxyTunnel {
  ProxyTunnel._();

  static Future<({TunnelSocket socket, Stream<Uint8List> input})> connect(
    String host,
    int port, {
    required Duration timeout,
    NetworkProxy? proxy,
    ProxyEndpoint? endpoint,
    bool useGateway = true,
  }) async {
    final net = proxy ?? NetworkProxy.instance;
    final gateway = net.gateway;
    if (useGateway && gateway.enabled) {
      // A dedicated client makes a timed-out handshake cancellable and uses
      // the same forward-proxy policy as all other requests.
      final client = HttpClient()..findProxy = net.findProxy;
      try {
        final ws = await WebSocket.connect(
          gateway.tunnel(host, port).toString(),
          headers: gateway.headers,
          customClient: client,
          compression: CompressionOptions.compressionOff,
        ).timeout(timeout);
        ws.pingInterval = const Duration(seconds: 30);
        return (
          socket: TunnelSocket(
            add: (bytes) => ws.add(Uint8List.fromList(bytes)),
            flush: () async {},
            destroy: () {
              unawaited(ws.close());
              client.close(force: true);
            },
          ),
          input: ws.map((frame) {
            if (frame is! List<int>) {
              throw const ProxyTunnelException(
                'AP tunnel received a text frame',
              );
            }
            return Uint8List.fromList(frame);
          }),
        );
      } catch (_) {
        client.close(force: true);
        rethrow;
      }
    }
    // Automatic configuration (PAC) must also resolve for these raw TCP
    // connections (the AP protocol doesn't use HttpClient)
    final resolved =
        endpoint ??
        await net.endpointForAsync(
          Uri(scheme: 'https', host: host, port: port),
        );
    if (resolved == null) {
      final socket = await Socket.connect(host, port, timeout: timeout);
      return (socket: TunnelSocket.tcp(socket), input: socket);
    }
    if (resolved.type == ProxyType.socks5) {
      return _socks5(host, port, resolved, timeout);
    }

    final socket = await Socket.connect(
      resolved.host,
      resolved.port,
      timeout: timeout,
    );
    final target = host.contains(':') ? '[$host]:$port' : '$host:$port';
    // Auth is sent only when manual proxy credentials are configured (we build
    // the CONNECT headers ourselves, so any characters in the username /
    // password are safe)
    final auth = net.mode == ProxyMode.manual && net.manualHasCredentials
        ? 'Proxy-Authorization: Basic ${base64Encode(utf8.encode('${net.manualUsername}:${net.manualPassword}'))}\r\n'
        : '';
    socket.add(
      ascii.encode('CONNECT $target HTTP/1.1\r\nHost: $target\r\n$auth\r\n'),
    );

    final output = StreamController<Uint8List>();
    final established = Completer<void>();
    final header = BytesBuilder(copy: false);
    var open = false;

    socket.listen(
      (data) {
        if (open) {
          output.add(data);
          return;
        }
        header.add(data);
        final bytes = header.toBytes();
        final end = _headerEnd(bytes);
        if (end < 0) {
          if (bytes.length > 16 * 1024) {
            _fail(
              established,
              socket,
              const ProxyTunnelException('Proxy response headers too long'),
            );
          }
          return;
        }
        final status = latin1.decode(bytes.sublist(0, end)).split('\r\n').first;
        if (RegExp(r'^HTTP/1\.[01] 407').hasMatch(status)) {
          // Missing or wrong credentials: say so explicitly, so it isn't
          // debugged for ages as "the proxy is down"
          _fail(
            established,
            socket,
            ProxyTunnelException(
              'Proxy authentication failed ($status): check the username and password',
            ),
          );
          return;
        }
        if (!RegExp(r'^HTTP/1\.[01] 2\d\d').hasMatch(status)) {
          _fail(
            established,
            socket,
            ProxyTunnelException('Proxy refused the connection: $status'),
          );
          return;
        }
        open = true;
        established.complete();
        // Bytes right after the response headers already belong to the target
        // server
        if (bytes.length > end + 4) {
          output.add(Uint8List.sublistView(bytes, end + 4));
        }
      },
      onError: (Object e) => established.isCompleted
          ? output.addError(e)
          : _fail(established, socket, e),
      onDone: () {
        if (!established.isCompleted) {
          _fail(
            established,
            socket,
            const ProxyTunnelException('Proxy closed the connection'),
          );
        }
        output.close();
      },
    );

    try {
      await established.future.timeout(timeout);
    } catch (_) {
      socket.destroy();
      rethrow;
    }
    return (socket: TunnelSocket.tcp(socket), input: output.stream);
  }

  /// SOCKS5 (RFC 1928, no auth + domain addressing): CONNECT to [host]:[port]
  /// and, like HTTP CONNECT, hand the bytes after the handshake to the caller.
  static Future<({TunnelSocket socket, Stream<Uint8List> input})> _socks5(
    String host,
    int port,
    ProxyEndpoint endpoint,
    Duration timeout,
  ) async {
    final socket = await Socket.connect(
      endpoint.host,
      endpoint.port,
      timeout: timeout,
    );
    final output = StreamController<Uint8List>();
    final established = Completer<void>();
    final pending = <int>[];
    final hostBytes = utf8.encode(host);
    var phase = 0; // 0 = awaiting greeting reply, 1 = awaiting CONNECT reply
    var done = false;

    void fail(Object error) {
      if (!established.isCompleted) established.completeError(error);
      socket.destroy();
    }

    void process() {
      while (!done) {
        if (phase == 0) {
          if (pending.length < 2) return;
          if (pending[0] != 5 || pending[1] != 0) {
            fail(
              const ProxyTunnelException(
                'SOCKS5 proxy does not support unauthenticated connections',
              ),
            );
            return;
          }
          pending.removeRange(0, 2);
          socket.add([
            5,
            1,
            0,
            3,
            hostBytes.length,
            ...hostBytes,
            (port >> 8) & 0xff,
            port & 0xff,
          ]);
          phase = 1;
          continue;
        }
        if (pending.length < 4) return;
        if (pending[0] != 5) {
          fail(const ProxyTunnelException('Invalid SOCKS5 proxy response'));
          return;
        }
        if (pending[1] != 0) {
          fail(
            ProxyTunnelException(
              'SOCKS5 proxy refused the connection: ${_socksReply(pending[1])}',
            ),
          );
          return;
        }
        final atyp = pending[3];
        int addressLength;
        if (atyp == 1) {
          addressLength = 4;
        } else if (atyp == 4) {
          addressLength = 16;
        } else if (atyp == 3) {
          if (pending.length < 5) return;
          addressLength = pending[4];
        } else {
          fail(
            const ProxyTunnelException(
              'SOCKS5 proxy returned an unknown address type',
            ),
          );
          return;
        }
        // VER + REP + RSV + ATYP + ADDR + PORT
        final replyLength = 4 + addressLength + 2 + (atyp == 3 ? 1 : 0);
        if (pending.length < replyLength) return;
        pending.removeRange(0, replyLength);
        done = true;
      }
    }

    socket.listen(
      (data) {
        if (done) {
          output.add(data);
          return;
        }
        pending.addAll(data);
        process();
        if (done && !established.isCompleted) established.complete();
        if (done && pending.isNotEmpty) {
          output.add(Uint8List.fromList(pending));
          pending.clear();
        }
      },
      onError: (Object e) =>
          established.isCompleted ? output.addError(e) : fail(e),
      onDone: () {
        if (!established.isCompleted) {
          fail(const ProxyTunnelException('Proxy closed the connection'));
        }
        output.close();
      },
    );
    socket.add([5, 1, 0]); // VER=5, NMETHODS=1, NO AUTH
    try {
      await established.future.timeout(timeout);
    } catch (_) {
      socket.destroy();
      rethrow;
    }
    return (socket: TunnelSocket.tcp(socket), input: output.stream);
  }

  /// Human-readable description of a SOCKS5 reply code (RFC 1928 §6).
  static String _socksReply(int code) => switch (code) {
    1 => 'general failure',
    2 => 'connection not allowed',
    3 => 'network unreachable',
    4 => 'host unreachable',
    5 => 'connection refused',
    6 => 'TTL expired',
    7 => 'command not supported',
    8 => 'address type not supported',
    _ => 'code $code',
  };

  static void _fail(Completer<void> established, Socket socket, Object error) {
    if (!established.isCompleted) established.completeError(error);
    socket.destroy();
  }

  /// Position of `\r\n\r\n`; -1 if absent.
  static int _headerEnd(Uint8List b) {
    for (var i = 0; i + 3 < b.length; i++) {
      if (b[i] == 13 && b[i + 1] == 10 && b[i + 2] == 13 && b[i + 3] == 10) {
        return i;
      }
    }
    return -1;
  }
}

class ProxyTunnelException implements Exception {
  final String message;
  const ProxyTunnelException(this.message);

  @override
  String toString() => message;
}
