/// An audio byte stream that can play while downloading.
///
/// The player fetches data by byte range via [read]: parts of the range not
/// yet downloaded wait for the download to progress.
/// The production implementation is in `http_range_audio.dart` (unencrypted
/// direct links such as podcasts are read with HTTP Range).
abstract class ProgressiveAudio {
  /// Total bytes of the playable part.
  int get length;

  /// MIME type (`audio/ogg` / `audio/mpeg`).
  String get contentType;

  /// Fraction downloaded (0 to 1).
  double get progress;

  /// Completes when the download finishes (success) or fails (throws the
  /// original error).
  Future<void> get done;

  /// Reads `[start, end)` (a null end means to the end).
  Stream<List<int>> read(int start, [int? end]);
}
