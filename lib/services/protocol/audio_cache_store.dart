/// Management interface for the local audio cache (used by the "Storage"
/// group in settings).
///
/// Implemented by EmeTrackAudioSource; tests can inject a fake. No method
/// throws: files that are in use (e.g. the track currently playing) are
/// skipped and the rest are processed as usual.
abstract class AudioCacheStore {
  /// Cache limit (bytes); lowering it immediately evicts least recently used
  /// files until under the limit.
  int get maxCacheBytes;
  set maxCacheBytes(int value);

  /// Current cache usage (bytes).
  Future<int> sizeBytes();

  /// Clears the cache and returns the bytes actually freed (files in use are
  /// kept).
  Future<int> clear();
}
