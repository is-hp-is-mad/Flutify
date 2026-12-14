/// `spotify:watch-feed:…` URI -> request parameters (matching the official
/// twa.java: segment 2 is feed_id; if the remaining segment count is odd, the
/// next segment is entity_id; the remaining paired segments and the query all
/// go into parameters, with `/` in values restored to `:`).
class WatchFeedRequestSpec {
  final String feedId;
  final String? entityId;
  final Map<String, String> parameters;

  const WatchFeedRequestSpec({
    required this.feedId,
    this.entityId,
    this.parameters = const {},
  });

  static const _prefix = 'spotify:watch-feed:';

  /// Returns null when parsing fails (not a watch-feed URI).
  static WatchFeedRequestSpec? fromUri(String uri) {
    if (!uri.startsWith(_prefix)) return null;
    final rest = uri.substring(_prefix.length);
    final q = rest.indexOf('?');
    final path = q < 0 ? rest : rest.substring(0, q);
    final query = q < 0 ? '' : rest.substring(q + 1);
    final segments = path.split(':').where((s) => s.isNotEmpty).toList();
    if (segments.isEmpty) return null;
    final feedId = segments.first;
    final remaining = segments.sublist(1);
    String? entityId;
    var start = 0;
    if (remaining.length.isOdd) {
      entityId = remaining.first;
      start = 1;
    }
    final parameters = <String, String>{};
    for (var i = start; i + 1 < remaining.length; i += 2) {
      parameters[remaining[i]] = remaining[i + 1];
    }
    for (final pair in query.split('&')) {
      if (pair.isEmpty) continue;
      final eq = pair.indexOf('=');
      final key = _decode(eq < 0 ? pair : pair.substring(0, eq));
      final value = eq < 0
          ? ''
          : _decode(pair.substring(eq + 1)).replaceAll('/', ':');
      if (key.isEmpty || key == 'presentAsOverlay') continue;
      parameters[key] = value;
    }
    return WatchFeedRequestSpec(
      feedId: feedId,
      entityId: entityId,
      parameters: parameters,
    );
  }

  /// Percent-decoding; returns the input unchanged when the encoding is
  /// invalid.
  static String _decode(String value) {
    try {
      return Uri.decodeQueryComponent(value);
    } catch (_) {
      return value;
    }
  }
}
