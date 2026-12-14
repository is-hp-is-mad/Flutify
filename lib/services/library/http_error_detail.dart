import 'dart:convert';

import 'package:http/http.dart' as http;

/// Description of a failed response: HTTP status code + the reason the
/// server gave (redacted, truncated), for display in the UI and logs.
String httpErrorDetail(http.Response res) {
  final reason = serverReason(res.bodyBytes);
  return reason.isEmpty
      ? 'HTTP ${res.statusCode}'
      : 'HTTP ${res.statusCode} · $reason';
}

/// Extracts a readable reason from an error response body: the message /
/// error field for JSON, otherwise the body text.
/// Strips likely credentials (Bearer, long token strings) and truncates;
/// never passes request headers or tokens through verbatim.
String serverReason(List<int> body, {int maxChars = 160}) {
  if (body.isEmpty) return '';
  var text = utf8.decode(body, allowMalformed: true).trim();
  try {
    final json = jsonDecode(text);
    final picked = _pickMessage(json);
    if (picked != null) text = picked;
  } catch (_) {
    // Not JSON: use the body text
  }
  // HTML error pages carry no readable information
  if (text.startsWith('<')) return '';
  text = text
      .replaceAll(
        RegExp(r'Bearer\s+[A-Za-z0-9._~+/=-]+', caseSensitive: false),
        'Bearer <redacted>',
      )
      .replaceAll(RegExp(r'[A-Za-z0-9_-]{40,}'), '<redacted>')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return text.length > maxChars ? '${text.substring(0, maxChars)}…' : text;
}

String? _pickMessage(Object? json) {
  if (json is String) return json;
  if (json is! Map) return null;
  for (final key in const [
    'message',
    'error_description',
    'error',
    'errorMessage',
    'reason',
  ]) {
    final v = json[key];
    if (v is String && v.trim().isNotEmpty) return v.trim();
    if (v is Map) {
      final nested = _pickMessage(v);
      if (nested != null) return nested;
    }
  }
  return null;
}
