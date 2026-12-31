import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/rust_core.dart';
import '../../core/utils/json_bytes.dart';
import '../../src/rust/api/backend.dart' as rust;
import '../rust_backend_bridge.dart';
import 'pathfinder_operations.dart';

/// GraphQL Pathfinder client (`api-partner.spotify.com/pathfinder/v2/query`).
///
/// Uses v2 like the desktop client: POST JSON
/// `{variables, operationName, extensions.persistedQuery}`. Request headers
/// (Bearer, client-token, desktop UA / app-platform) come from [headers], so
/// they match the session identity.
class PathfinderClient {
  static const String endpoint =
      'https://api-partner.spotify.com/pathfinder/v2/query';

  final http.Client _client;
  final Future<Map<String, String>> Function() headers;
  final Future<void> Function()? onUnauthorized;
  final bool useRustBackend;

  PathfinderClient(
    this._client, {
    required this.headers,
    this.onUnauthorized,
    this.useRustBackend = false,
  });

  /// Runs a query and returns `data`; throws [PathfinderException] on a
  /// non-200 HTTP status, or when the response has errors and no data.
  ///
  /// [failOnErrors]: throw whenever the response has errors, even with data.
  /// Used for writes: a query can tolerate some fields failing, but a write
  /// must never treat "not written" as success.
  Future<Map<String, dynamic>> query(
    PathfinderOperation op,
    Map<String, Object?> variables, {
    bool failOnErrors = false,
  }) async {
    if (useRustBackend && RustCore.ready && !failOnErrors) {
      final proxy = await RustBackendBridge.proxyForUrl(endpoint);
      if (proxy != null) {
        try {
          final jsonStr = await rust.rustPathfinderQuery(
            operation: op.name,
            hash: op.sha256Hash,
            variablesJson: jsonEncode(variables),
            proxy: proxy,
          );
          final decoded = jsonDecode(jsonStr);
          if (decoded is Map<String, dynamic>) return decoded;
        } catch (e) {
          final msg = e.toString();
          final httpMatch = RegExp(r'http:(\d{3}):').firstMatch(msg);
          if (httpMatch != null) {
            final code = int.parse(httpMatch.group(1)!);
            throw PathfinderException(op.name, code, msg);
          }
          // For non-HTTP errors that can fall back (e.g. Rust session not
          // synced), continue on the Dart path
          if (!msg.contains('auth:missing')) {
            final lower = msg.toLowerCase();
            throw PathfinderException(
              op.name,
              0,
              msg,
              hashStale:
                  lower.contains('persistedquery') ||
                  lower.contains('persisted query'),
            );
          }
        }
      }
    }
    final body = jsonEncode({
      'variables': variables,
      'operationName': op.name,
      'extensions': {
        'persistedQuery': {'version': 1, 'sha256Hash': op.sha256Hash},
      },
    });
    Future<http.Response> send() async => _client.post(
      Uri.parse(endpoint),
      headers: {
        ...await headers(),
        'content-type': 'application/json;charset=UTF-8',
      },
      body: body,
    );
    var res = await send();
    if (res.statusCode == 401 && onUnauthorized != null) {
      try {
        await onUnauthorized!();
        res = await send();
      } catch (_) {}
    }

    Object? json;
    try {
      // Home / album / artist / search / playlist completion responses can be
      // several MB: decode large responses on a background isolate so the UI
      // doesn't stall
      json = await decodeJsonBytes(res.bodyBytes);
    } catch (_) {}
    final data = json is Map<String, dynamic> ? json['data'] : null;
    if (res.statusCode != 200 || data is! Map<String, dynamic>) {
      final errors = json is Map<String, dynamic> ? json['errors'] : null;
      final hashStale = _isHashStale(errors);
      throw PathfinderException(
        op.name,
        res.statusCode,
        errors?.toString() ?? '',
        hashStale: hashStale,
      );
    }
    final errors = (json as Map<String, dynamic>)['errors'];
    if (failOnErrors && errors is List && errors.isNotEmpty) {
      throw PathfinderException(
        op.name,
        res.statusCode,
        errors.toString(),
        hashStale: _isHashStale(errors),
      );
    }
    return data;
  }

  /// Proxy used when Rust queries and parses directly (`api/pathfinder.rs`);
  /// null means hand off to Dart (Rust not enabled, Rust core not loaded, or
  /// the self-hosted gateway is needed).
  Future<String?> rustProxy() async {
    if (!useRustBackend || !RustCore.ready) return null;
    return RustBackendBridge.proxyForUrl(endpoint);
  }

  /// Runs one Rust typed query, converting errors by the rules of [query]:
  /// `http:{status}:` → [PathfinderException], `format:{说明}` →
  /// [FormatException]; an unsynced Rust session (`auth:missing`) throws
  /// [RustPathfinderUnavailable], and the caller falls back to Dart.
  Future<T> runRust<T>(
    PathfinderOperation op,
    Future<T> Function() call,
  ) async {
    try {
      return await call();
    } catch (e) {
      final msg = e.toString();
      final httpMatch = RegExp(r'http:(\d{3}):').firstMatch(msg);
      if (httpMatch != null) {
        throw PathfinderException(op.name, int.parse(httpMatch.group(1)!), msg);
      }
      if (msg.contains('auth:missing')) throw const RustPathfinderUnavailable();
      final format = RegExp(r'format:(.*)$').firstMatch(msg);
      if (format != null) throw FormatException(format.group(1)!.trim());
      final lower = msg.toLowerCase();
      throw PathfinderException(
        op.name,
        0,
        msg,
        hashStale:
            lower.contains('persistedquery') ||
            lower.contains('persisted query'),
      );
    }
  }

  /// After the desktop client updates, old sha256Hash values are rejected by
  /// the server with a `PersistedQueryNotFound`-style error (code / message
  /// wording varies slightly across versions).
  static bool _isHashStale(Object? errors) {
    if (errors is! List) return false;
    for (final e in errors) {
      if (e is! Map) continue;
      final code =
          (e['extensions'] is Map ? (e['extensions'] as Map)['code'] : null)
              ?.toString() ??
          '';
      final message = e['message']?.toString() ?? '';
      if (code.toLowerCase().contains('persistedquery') ||
          message.toLowerCase().contains('persisted query') ||
          message.toLowerCase().contains('persistedquery')) {
        return true;
      }
    }
    return false;
  }
}

class PathfinderException implements Exception {
  final String operation;
  final int statusCode;
  final String detail;

  /// The persisted query hash is stale (old hash rejected after a desktop
  /// client update). Only updating the client fixes it.
  final bool hashStale;

  const PathfinderException(
    this.operation,
    this.statusCode,
    this.detail, {
    this.hashStale = false,
  });

  /// User-facing description that can be shown directly.
  String get message => hashStale
      ? 'Spotify 桌面客户端已升级，本版本的查询签名已失效，请更新 Flutify 后重试'
      : 'Pathfinder $operation 失败（HTTP $statusCode）$detail';

  @override
  String toString() => message;
}

/// The Rust session isn't synced yet, so this Pathfinder query goes to Dart
/// HTTP.
class RustPathfinderUnavailable implements Exception {
  const RustPathfinderUnavailable();
}
