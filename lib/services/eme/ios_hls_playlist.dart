import 'dart:convert';

typedef HlsSlice = ({int start, int length});

/// Give AVFoundation a stable resource length for each fMP4 fragment, even
/// when the backing file is still downloading. No media bytes are modified.
class IosHlsPlaylist {
  final int generation;
  final String text;
  final Map<String, HlsSlice> slices;

  IosHlsPlaylist._(this.generation, this.text, this.slices);

  static final _range = RegExp(r'^(\d+)(?:@(\d+))?$');
  static final _mapRange = RegExp(r',BYTERANGE="(\d+@\d+)"');

  static HlsSlice? _parse(String raw, int? previousEnd) {
    final match = _range.firstMatch(raw);
    if (match == null) return null;
    final length = int.tryParse(match[1]!);
    final start = match[2] == null ? previousEnd : int.tryParse(match[2]!);
    if (length == null ||
        length <= 0 ||
        start == null ||
        start < 0 ||
        start + length < start) {
      return null;
    }
    return (start: start, length: length);
  }

  /// Only transform the single-file layout produced by our local server.
  /// Preserve the original playlist on unfamiliar input.
  static IosHlsPlaylist? fromLocal(String text, String origin, int generation) {
    final media = '$origin/audio/current.m4a';
    final slices = <String, HlsSlice>{};
    final out = <String>[];
    HlsSlice? pending;
    int? previousEnd;
    for (final line in const LineSplitter().convert(text)) {
      if (line.startsWith('#EXT-X-MAP:')) {
        final match = _mapRange.firstMatch(line);
        if (match == null || !line.contains('URI="$media"')) return null;
        final slice = _parse(match[1]!, null);
        if (slice == null) return null;
        final path = '/audio/$generation/init-${slices.length}.mp4';
        slices[path] = slice;
        out.add(
          line.replaceFirst(match[0]!, '').replaceFirst(media, '$origin$path'),
        );
      } else if (line.startsWith('#EXT-X-BYTERANGE:')) {
        if (pending != null) return null;
        pending = _parse(
          line.substring('#EXT-X-BYTERANGE:'.length),
          previousEnd,
        );
        if (pending == null) return null;
      } else if (line.isNotEmpty && !line.startsWith('#')) {
        if (line != media || pending == null) return null;
        final path = '/audio/$generation/${slices.length}.m4s';
        slices[path] = pending;
        previousEnd = pending.start + pending.length;
        pending = null;
        out.add('$origin$path');
      } else {
        out.add(line);
      }
    }
    if (pending != null || previousEnd == null) return null;
    return IosHlsPlaylist._(generation, '${out.join('\n')}\n', slices);
  }
}
