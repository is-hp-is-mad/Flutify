/// Parsing for the manual sign-in, where the user pastes the `sp_dc` cookie
/// (and optionally the User-Agent) copied from a browser that is signed in to
/// open.spotify.com. Used when the in-app WebView cannot finish the sign-in,
/// e.g. a head unit whose Android System WebView is too old (issue #133).
library;

/// Characters a cookie value may hold here (base64url plus a few that
/// browsers leave percent-encoded or padded).
final RegExp _cookieValue = RegExp(r'^[A-Za-z0-9._~%+/=-]+$');

/// Shortest value accepted; real sp_dc values are well over 100 characters,
/// so anything this short is a copy mistake.
const int _minSpDcLength = 32;

/// Longest User-Agent accepted.
const int maxManualUserAgentLength = 512;

/// Extracts the sp_dc value from what the user pasted: the bare value, a
/// `sp_dc=...` pair, or a whole `Cookie:` header / `document.cookie` string.
/// Surrounding quotes and whitespace are ignored. Returns null when no valid
/// value is found.
String? parseSpDcInput(String raw) {
  var text = _unquote(raw.trim());
  if (text.isEmpty) return null;
  if (text.toLowerCase().startsWith('cookie:')) {
    text = text.substring('cookie:'.length).trim();
  }
  String? value;
  if (text.contains(';') || _startsWithName(text)) {
    for (final part in text.split(';')) {
      final pair = part.trim();
      final eq = pair.indexOf('=');
      if (eq <= 0) continue;
      if (pair.substring(0, eq).trim() == 'sp_dc') {
        value = pair.substring(eq + 1).trim();
        break;
      }
    }
    if (value == null) return null;
  } else {
    value = text;
  }
  value = _unquote(value);
  if (value.length < _minSpDcLength || !_cookieValue.hasMatch(value)) {
    return null;
  }
  return value;
}

/// Thrown by [parseUserAgentInput] for a value that cannot be sent as an
/// HTTP header.
class InvalidUserAgentException implements Exception {
  const InvalidUserAgentException();
}

/// The optional User-Agent: null when left empty; otherwise one line of
/// printable ASCII (a header value), with surrounding quotes removed.
/// Throws [InvalidUserAgentException] otherwise.
String? parseUserAgentInput(String raw) {
  var text = _unquote(raw.trim());
  if (text.toLowerCase().startsWith('user-agent:')) {
    text = text.substring('user-agent:'.length).trim();
  }
  if (text.isEmpty) return null;
  if (text.length > maxManualUserAgentLength) {
    throw const InvalidUserAgentException();
  }
  for (final unit in text.codeUnits) {
    if (unit < 0x20 || unit > 0x7e) throw const InvalidUserAgentException();
  }
  return text;
}

/// Whether [text] opens with a short cookie name and `=` (a `name=value`
/// pair). A bare sp_dc value only has `=` as padding at its far end.
bool _startsWithName(String text) =>
    RegExp(r'^[A-Za-z_][A-Za-z0-9_\-]{0,40}\s*=').hasMatch(text);

String _unquote(String text) {
  if (text.length >= 2) {
    final first = text[0];
    final last = text[text.length - 1];
    if ((first == '"' || first == "'") && first == last) {
      return text.substring(1, text.length - 1).trim();
    }
  }
  return text;
}
