import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// One message pushed by the dealer
/// (`{"type":"message","uri":…,"headers":{…},"payloads":[…]}`).
///
/// [payloads] are already decoded by content:
/// - JSON object / array: as is;
/// - base64 string: decoded to bytes (decompressed first when
///   `Transfer-Encoding: gzip` is set or the gzip magic `1f 8b` is present);
///   if they parse as UTF-8 + JSON into a Map / List the parsed result is
///   given, otherwise they stay as [Uint8List];
/// - If base64 decoding fails the original string is kept; if gzip can't be
///   inflated the compressed bytes are kept. Callers can simply ignore such
///   payloads.
class DealerMessage {
  final String type;
  final String uri;
  final Map<String, String> headers;
  final List<Object?> payloads;

  const DealerMessage({
    this.type = 'message',
    this.uri = '',
    this.headers = const {},
    this.payloads = const [],
  });

  /// Gets a header by name, case-insensitively (the server has used both
  /// `Spotify-Connection-Id` and `content-type` style spellings).
  String? header(String name) {
    final lower = name.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == lower) return entry.value;
    }
    return null;
  }

  factory DealerMessage.fromJson(Map<String, dynamic> json) {
    final headers = <String, String>{
      for (final entry in ((json['headers'] as Map?) ?? const {}).entries)
        '${entry.key}': '${entry.value}',
    };
    final isGzip = headers.entries.any(
      (e) => e.key.toLowerCase() == 'transfer-encoding' && e.value == 'gzip',
    );
    final rawPayloads = json['payloads'];
    return DealerMessage(
      type: json['type'] as String? ?? '',
      uri: json['uri'] as String? ?? '',
      headers: headers,
      payloads: [
        if (rawPayloads is List)
          for (final p in rawPayloads) decodePayload(p, gzipped: isGzip),
      ],
    );
  }

  /// Decodes a single payload; see the class docs for the rules.
  static Object? decodePayload(Object? raw, {bool gzipped = false}) {
    if (raw is! String) return raw;
    Uint8List bytes;
    try {
      bytes = base64.decode(raw);
    } on FormatException {
      return raw;
    }
    if (gzipped || (bytes.length > 2 && bytes[0] == 0x1f && bytes[1] == 0x8b)) {
      try {
        bytes = Uint8List.fromList(gzip.decode(bytes));
      } catch (_) {
        // Declared gzip but can't be inflated: keep the raw bytes
        return bytes;
      }
    }
    try {
      final json = jsonDecode(utf8.decode(bytes));
      if (json is Map || json is List) return json;
    } catch (_) {}
    return bytes;
  }
}

/// A command the dealer sends to a playing device and expects an answer to
/// (`{"type":"request","message_ident":…,"key":…,"payload":{…}}`).
class DealerRequest {
  /// What is asked, e.g. `hm://connect-state/v1/player/command`.
  final String ident;
  final Map<String, dynamic> payload;
  final void Function(bool success) _reply;
  bool _replied = false;

  DealerRequest(this.ident, this.payload, this._reply);

  /// Answers the request; only the first answer is sent.
  void reply({required bool success}) {
    if (_replied) return;
    _replied = true;
    _reply(success);
  }

  /// Returns null when the payload can't be read. It is JSON, usually gzipped
  /// and base64-encoded in `payload.compressed`.
  static DealerRequest? fromJson(
    Map<String, dynamic> json,
    void Function(bool success) reply,
  ) {
    final raw = json['payload'];
    if (raw is! Map) return null;
    final compressed = raw['compressed'];
    final payload = compressed is String
        ? DealerMessage.decodePayload(compressed)
        : raw;
    if (payload is! Map) return null;
    return DealerRequest(
      json['message_ident'] as String? ?? '',
      payload.cast<String, dynamic>(),
      reply,
    );
  }
}
