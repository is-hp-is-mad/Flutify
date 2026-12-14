import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import '../cache/cache_location.dart';

/// Local cache for lyrics filled in from LRCLIB: `<dir>/<sha1(key)>.lrc`, so
/// the same song doesn't go online to pick lyrics again.
///
/// Only the selected original lyrics are cached (already aligned to
/// Simplified/Traditional); "not found" isn't persisted and is retried on the
/// next launch.
/// Ordinary read/write failures are silent; an explicit cleanup returns the
/// actual space freed and the failure count.
class LyricsDiskCache {
  final Directory _directory;
  final Directory Function()? directoryProvider;
  final CacheLock lock;
  int generation = 0;
  Directory get directory => directoryProvider?.call() ?? _directory;

  LyricsDiskCache(this._directory, {this.directoryProvider, CacheLock? lock})
    : lock = lock ?? CacheLock();

  File _file(String key) => File(
    '${directory.path}${Platform.pathSeparator}${sha1.convert(utf8.encode(key))}.lrc',
  );

  Future<String?> read(String key) => lock.run(() async {
    try {
      final file = _file(key);
      return await file.exists() ? await file.readAsString() : null;
    } catch (_) {
      return null;
    }
  });

  Future<void> write(String key, String lrc, {int? expectedGeneration}) =>
      lock.run(() async {
        if (expectedGeneration != null && expectedGeneration != generation) {
          return;
        }
        try {
          await directory.create(recursive: true);
          await _file(key).writeAsString(lrc, flush: true);
        } catch (_) {}
      });

  Future<void> remove(String key) => lock.run(() async {
    generation++;
    try {
      final file = _file(key);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  });

  /// Evicts expired cache files by key in bulk (doesn't increment
  /// [generation], so concurrent writes for other tracks aren't interrupted).
  Future<int> evictKeys(Iterable<String> keys) =>
      lock.run(() => evictKeysUnlocked(keys));

  /// Internal eviction entry for when the caller already holds the same
  /// [lock], to avoid a nested deadlock on the non-reentrant [CacheLock].
  Future<int> evictKeysUnlocked(Iterable<String> keys) async {
    var deleted = 0;
    for (final key in keys) {
      try {
        final file = _file(key);
        if (await file.exists()) {
          await file.delete();
          deleted++;
        }
      } catch (_) {}
    }
    return deleted;
  }

  /// Number of cached lyrics.
  Future<int> count() async {
    try {
      if (!await directory.exists()) return 0;
      return await directory
          .list()
          .where((e) => e is File && e.path.endsWith('.lrc'))
          .length;
    } catch (_) {
      return 0;
    }
  }

  Future<CacheResult> clear({Future<CacheResult> Function()? clearFiles}) {
    generation++;
    return clearFiles != null
        ? clearFiles()
        : lock.run(() => CacheLocation.clearDirectory(directory.path));
  }
}
