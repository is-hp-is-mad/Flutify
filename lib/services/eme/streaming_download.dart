import 'dart:async';

/// Progress registry for streaming downloads: when the EME player fetches a
/// segment by BYTERANGE and the range isn't downloaded yet, it waits for it.
///
/// The data source (EmeTrackAudioSource) writes progress; the player (the
/// EmePlayer's local HTTP server) waits as needed.
/// Key = cache file path.
class StreamingDownload {
  /// Bytes on disk (growing sequentially from 0).
  int available = 0;

  /// Download finished (or failed) flag.
  bool done = false;

  /// Failure reason (done=true and error is non-null).
  Object? error;

  /// Expected total bytes (0 when unknown).
  int expectedTotal = 0;

  final _progress = StreamController<void>.broadcast();

  /// Reports progress (called for every chunk written).
  void report(int availableBytes) {
    available = availableBytes;
    if (!_progress.hasListener) return;
    _progress.add(null);
  }

  /// Marks as done (a non-null [err] means failure).
  void finish([Object? err]) {
    done = true;
    error = err;
    if (_progress.hasListener) _progress.add(null);
  }

  /// Waits until at least [bytes] bytes are available (or the download
  /// ends). A 30s timeout counts as failure.
  Future<void> waitFor(int bytes) async {
    final deadline = DateTime.now().add(const Duration(seconds: 30));
    while (available < bytes && !done) {
      if (DateTime.now().isAfter(deadline)) {
        throw TimeoutException('流式下载等待超时（需要 $bytes，现有 $available）');
      }
      await _progress.stream.first.timeout(
        const Duration(seconds: 5),
        onTimeout: () {},
      );
    }
    if (available < bytes && done && error != null) {
      throw StateError('流式下载失败：$error');
    }
  }

  void dispose() {
    _progress.close();
  }
}

/// Streaming downloads in progress (registered by file path).
class StreamingDownloads {
  StreamingDownloads._();

  static final Map<String, StreamingDownload> _active = {};

  static StreamingDownload begin(String path) {
    final d = StreamingDownload();
    _active[path] = d;
    return d;
  }

  /// Looks one up (null if not registered = not streaming / already done).
  static StreamingDownload? of(String path) => _active[path];

  static void end(String path) {
    _active.remove(path)?.dispose();
  }
}
