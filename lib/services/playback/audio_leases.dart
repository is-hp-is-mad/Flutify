import '../protocol/track_audio_loader.dart';

/// Keeps a [LoadedAudio] alive while anyone still needs it.
///
/// Loaders hand the same object to everyone who opens a song while it is being
/// opened: two quick taps on a row, or A, B, A in a hurry. All but the last of
/// those attempts are stale by then, and each used to release what it got,
/// which cancelled the download the last one was about to play.
class AudioLeases {
  final Map<String, int> _opening = {};
  final Map<LoadedAudio, ({String key, int holders})> _held = Map.identity();

  /// Opens [key]. The caller holds the result until it calls [release].
  Future<LoadedAudio> open(
    String key,
    Future<LoadedAudio> Function() open,
  ) async {
    _opening[key] = (_opening[key] ?? 0) + 1;
    try {
      final audio = await open();
      _held[audio] = (key: key, holders: (_held[audio]?.holders ?? 0) + 1);
      return audio;
    } finally {
      final left = _opening[key]! - 1;
      left > 0 ? _opening[key] = left : _opening.remove(key);
      _releaseUnused();
    }
  }

  /// Gives up one hold on [audio]. It is released right away unless someone
  /// else holds it or may still be given it.
  void release(LoadedAudio audio) {
    final held = _held[audio];
    if (held == null) return;
    _held[audio] = (key: held.key, holders: held.holders - 1);
    _releaseUnused();
  }

  void _releaseUnused() {
    final unused = [
      for (final MapEntry(key: audio, value: held) in _held.entries)
        if (held.holders <= 0 && !_opening.containsKey(held.key)) audio,
    ];
    for (final audio in unused) {
      _held.remove(audio);
      audio.release();
    }
  }
}
