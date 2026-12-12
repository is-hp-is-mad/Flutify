import 'dart:convert';

import 'package:http/http.dart' as http;

/// 失败响应的说明：HTTP 状态码 + 服务端给的原因（脱敏、截短），供界面和日志显示。
String httpErrorDetail(http.Response res) {
  final reason = serverReason(res.bodyBytes);
  return reason.isEmpty ? 'HTTP ${res.statusCode}' : 'HTTP ${res.statusCode} · $reason';
}

/// 从错误响应体里取出可读的原因：JSON 取 message / error 字段，否则用正文。
/// 去掉疑似凭据（Bearer、长 token 串）并截短，绝不原样带出请求头或令牌。
String serverReason(List<int> body, {int maxChars = 160}) {
  if (body.isEmpty) return '';
  var text = utf8.decode(body, allowMalformed: true).trim();
  try {
    final json = jsonDecode(text);
    final picked = _pickMessage(json);
    if (picked != null) text = picked;
  } catch (_) {
    // 不是 JSON：用正文
  }
  // HTML 错误页没有可读信息
  if (text.startsWith('<')) return '';
  text = text
      .replaceAll(RegExp(r'Bearer\s+[A-Za-z0-9._~+/=-]+', caseSensitive: false), 'Bearer <redacted>')
      .replaceAll(RegExp(r'[A-Za-z0-9_-]{40,}'), '<redacted>')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return text.length > maxChars ? '${text.substring(0, maxChars)}…' : text;
}

String? _pickMessage(Object? json) {
  if (json is String) return json;
  if (json is! Map) return null;
  for (final key in const ['message', 'error_description', 'error', 'errorMessage', 'reason']) {
    final v = json[key];
    if (v is String && v.trim().isNotEmpty) return v.trim();
    if (v is Map) {
      final nested = _pickMessage(v);
      if (nested != null) return nested;
    }
  }
  return null;
}
