import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/playback_session.dart';

/// Persistence for the last playback session. PlaybackProvider depends only on
/// this interface; tests can use an in-memory implementation.
abstract class PlaybackSessionStore {
  /// Read synchronously at startup (restores the playback bar before the first
  /// frame, avoiding a flash of empty state).
  PlaybackSession? read();

  Future<void> write(PlaybackSession session);

  Future<void> clear();
}

/// Stored as a JSON file in the app data directory.
///
/// Not in SharedPreferences: on desktop every write rewrites the whole
/// preferences file (including the library cache), while playback progress
/// needs saving periodically. Writes go to `.tmp` first and are then renamed,
/// so a process killed midway never leaves a half-written file; for several
/// writes in a row only the latest is kept (once the previous write finishes,
/// the latest content is written).
class FilePlaybackSessionStore implements PlaybackSessionStore {
  final File file;

  FilePlaybackSessionStore(this.file);

  Future<void>? _writing;
  PlaybackSession? _pending;

  @override
  PlaybackSession? read() {
    try {
      if (!file.existsSync()) return null;
      return PlaybackSession.fromJson(jsonDecode(file.readAsStringSync()));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(PlaybackSession session) {
    _pending = session;
    return _writing ??= _drain().whenComplete(() => _writing = null);
  }

  Future<void> _drain() async {
    while (_pending != null) {
      final session = _pending!;
      _pending = null;
      try {
        await file.parent.create(recursive: true);
        final tmp = File('${file.path}.tmp');
        await tmp.writeAsString(jsonEncode(session.toJson()), flush: true);
        try {
          await tmp.rename(file.path);
        } on FileSystemException {
          // Fall back for platforms where rename does not replace an
          // existing file; deleting first would leave a window with no
          // session file at all.
          if (file.existsSync()) await file.delete();
          await tmp.rename(file.path);
        }
      } catch (_) {
        // A failed write (disk full / file locked) only affects restoring on
        // the next launch; it doesn't interrupt playback
      }
    }
  }

  @override
  Future<void> clear() async {
    _pending = null;
    await _writing;
    try {
      if (file.existsSync()) await file.delete();
    } catch (_) {}
  }
}

/// In-memory implementation (for tests / when no storage directory is given).
class MemoryPlaybackSessionStore implements PlaybackSessionStore {
  PlaybackSession? session;

  MemoryPlaybackSessionStore([this.session]);

  @override
  PlaybackSession? read() => session;

  @override
  Future<void> write(PlaybackSession session) async => this.session = session;

  @override
  Future<void> clear() async => session = null;
}
