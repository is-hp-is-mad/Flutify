import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../../models/lyrics.dart';
import '../../models/lyrics_query.dart';
import '../cache/cache_location.dart';
import 'lyrics_disk_cache.dart';

/// Result of one smart lyrics expiry sweep.
class SmartLyricsSweepResult {
  final Set<String> evictedTrackIds;
  final int deletedFiles;
  final int freedBytes;

  const SmartLyricsSweepResult({
    this.evictedTrackIds = const {},
    this.deletedFiles = 0,
    this.freedBytes = 0,
  });

  int get evictedCount => evictedTrackIds.length;
}

/// Per-track metadata entry in the smart lyrics index.
class SmartLyricsIndexEntry {
  final String trackId;
  final String fileName;
  final int createdAtMs;
  final int lastPlayedAtMs;
  final String configSignature;
  final bool isEmpty;
  final List<String> sourceKeys;

  const SmartLyricsIndexEntry({
    required this.trackId,
    required this.fileName,
    required this.createdAtMs,
    required this.lastPlayedAtMs,
    required this.configSignature,
    required this.isEmpty,
    this.sourceKeys = const [],
  });

  SmartLyricsIndexEntry copyWith({
    int? createdAtMs,
    int? lastPlayedAtMs,
    String? configSignature,
    bool? isEmpty,
    List<String>? sourceKeys,
  }) => SmartLyricsIndexEntry(
    trackId: trackId,
    fileName: fileName,
    createdAtMs: createdAtMs ?? this.createdAtMs,
    lastPlayedAtMs: lastPlayedAtMs ?? this.lastPlayedAtMs,
    configSignature: configSignature ?? this.configSignature,
    isEmpty: isEmpty ?? this.isEmpty,
    sourceKeys: sourceKeys ?? this.sourceKeys,
  );

  Map<String, dynamic> toJson() => {
    'trackId': trackId,
    'fileName': fileName,
    'createdAtMs': createdAtMs,
    'lastPlayedAtMs': lastPlayedAtMs,
    'configSignature': configSignature,
    if (isEmpty) 'isEmpty': true,
    if (sourceKeys.isNotEmpty) 'sourceKeys': sourceKeys,
  };

  static SmartLyricsIndexEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final trackId = raw['trackId'];
    final fileName = raw['fileName'];
    final createdAtMs = raw['createdAtMs'];
    final lastPlayedAtMs = raw['lastPlayedAtMs'];
    final configSignature = raw['configSignature'];
    if (trackId is! String ||
        trackId.isEmpty ||
        fileName is! String ||
        fileName.isEmpty ||
        createdAtMs is! int ||
        lastPlayedAtMs is! int ||
        configSignature is! String) {
      return null;
    }
    final rawKeys = raw['sourceKeys'];
    final sourceKeys = rawKeys is List
        ? List<String>.unmodifiable(
            rawKeys.whereType<String>().where((k) => k.isNotEmpty),
          )
        : const <String>[];
    return SmartLyricsIndexEntry(
      trackId: trackId,
      fileName: fileName,
      createdAtMs: createdAtMs,
      lastPlayedAtMs: lastPlayedAtMs,
      configSignature: configSignature,
      isEmpty: raw['isEmpty'] as bool? ?? false,
      sourceKeys: sourceKeys,
    );
  }
}

/// Smart persistent lyrics cache (stores fully parsed [SpotifyLyrics] on disk
/// per track ID, with automatic eviction after an idle TTL).
///
/// Design notes:
/// - All files live flat in [directory] (fully compatible with
///   [CacheLocation.transferDirectory] / [CacheLocation.clearDirectory]; no
///   subdirectories):
///   - `smart_lyrics_index.json`: lightweight index (`trackId` /
///     `lastPlayedAtMs` / `createdAtMs` / `configSignature` / `sourceKeys`),
///     a single file that loads instantly on cold start;
///   - `resolved_<sha1(trackId)>.json`: the full [SpotifyLyrics] (word-level
///     `wordTimings`, backing vocals, duet alignment, translation,
///     pronunciation, credits) plus self-contained metadata (so the index can
///     be rebuilt if it gets corrupted).
/// - **Zero repeat network requests**: when the settings signature matches and
///   the entry hasn't expired, it's served straight from disk (`< 2ms`);
/// - **Cleanup by playback activity**: each play refreshes `lastPlayedAtMs`
///   (index writes are debounced in the background and never block playback);
///   on launch / when the retention period changes / on periodic sweeps,
///   tracks idle longer than the limit are deleted together with their
///   external source caches (AMLL / LRCLIB / QQ / NetEase);
/// - **Safety cap**: keeps at most [defaultMaxEntries] (2000) tracks by
///   default, evicting the least recently played (LRU) beyond that;
/// - **Short TTL for definite "no lyrics"**: definite no-lyrics results
///   (`lines.isEmpty` and `cacheable == true`) are cached for [emptyLyricsTtl]
///   (3 days), which avoids hammering the APIs while still refetching once a
///   new song gets lyrics; `cacheable == false` results such as network errors
///   are never written to disk.
class SmartLyricsCache {
  static const int schemaVersion = 1;
  static const int defaultMaxEntries = 2000;
  static const Duration defaultEmptyLyricsTtl = Duration(days: 3);
  static const Duration defaultFlushDebounce = Duration(seconds: 1);

  /// `touch` calls closer together than this don't trigger another index write.
  static const Duration defaultTouchThrottle = Duration(seconds: 60);

  /// When the last recorded play is older than this, a `read()` hit flushes to
  /// disk immediately so the renewal isn't lost on a sudden exit.
  static const Duration defaultImmediatePersistGap = Duration(hours: 1);

  static const String indexFileName = 'smart_lyrics_index.json';
  static const String _resolvedPrefix = 'resolved_';
  static const String _resolvedSuffix = '.json';

  final Directory _directory;
  final Directory Function()? directoryProvider;
  final CacheLock lock;
  final DateTime Function() _now;
  final int maxEntries;
  final Duration emptyLyricsTtl;
  final Duration flushDebounce;
  final Duration touchThrottle;
  final Duration immediatePersistGap;
  final List<LyricsDiskCache> _sourceCaches;

  /// Incremented when the whole store is cleared, invalidating late writes and
  /// flushes issued before the clear.
  int generation = 0;

  /// Incremented when a single track is refetched; invalidates only that
  /// track's late writes.
  final Map<String, int> _trackGenerations = {};

  final Map<String, SmartLyricsIndexEntry> _index = {};
  final Map<String, int> _pendingTouches = {};
  bool _loaded = false;
  String? _loadedDirectoryPath;
  bool _dirty = false;
  Timer? _flushTimer;
  int _tmpSeq = 0;

  Directory get directory => directoryProvider?.call() ?? _directory;

  SmartLyricsCache(
    this._directory, {
    this.directoryProvider,
    CacheLock? lock,
    DateTime Function()? now,
    this.maxEntries = defaultMaxEntries,
    this.emptyLyricsTtl = defaultEmptyLyricsTtl,
    this.flushDebounce = defaultFlushDebounce,
    this.touchThrottle = defaultTouchThrottle,
    this.immediatePersistGap = defaultImmediatePersistGap,
    List<LyricsDiskCache> sourceCaches = const [],
  }) : lock = lock ?? CacheLock(),
       _now = now ?? DateTime.now,
       _sourceCaches = List<LyricsDiskCache>.from(sourceCaches);

  /// Attaches related source disk caches (deduplicated) so their raw `.lrc`
  /// caches are deleted along with expiry / LRU eviction.
  void attachSourceCaches(Iterable<LyricsDiskCache> caches) {
    for (final cache in caches) {
      if (!_sourceCaches.contains(cache)) {
        _sourceCaches.add(cache);
      }
    }
  }

  /// Number of cached tracks in the loaded index (synchronous read, for live
  /// display in settings).
  int get countSync => _index.length;

  /// Read-only view of the track IDs in the loaded index.
  Set<String> get cachedTrackIds => Set.unmodifiable(_index.keys);

  /// Reads a track's metadata snapshot from the index (for tests and
  /// diagnostics).
  SmartLyricsIndexEntry? entrySync(String trackId) => _index[trackId];

  int trackGeneration(String trackId) => _trackGenerations[trackId] ?? 0;

  static String resolvedFileName(String trackId) =>
      '$_resolvedPrefix${sha1.convert(utf8.encode(trackId))}$_resolvedSuffix';

  File _fileForName(String name) =>
      File('${directory.path}${Platform.pathSeparator}$name');

  File get _indexFile => _fileForName(indexFileName);

  /// Loads the disk index asynchronously (idempotent; reloads automatically if
  /// the cache directory moved via [directoryProvider] or [forceReload] is
  /// true).
  Future<void> initialize({bool forceReload = false}) => lock.run(() async {
    if (forceReload) {
      _loaded = false;
      _loadedDirectoryPath = null;
    }
    await _ensureLoadedUnlocked();
    if (_dirty) {
      await _writeIndexUnlocked();
    }
  });

  /// Reads a track's persisted lyrics.
  ///
  /// - Returns null on a config signature mismatch (the file isn't deleted;
  ///   the caller re-parses and overwrites it);
  /// - Past the idle TTL (or the short TTL for empty lyrics), immediately
  ///   cleans up the track's parsed and source caches and returns null;
  /// - On a hit, updates `lastPlayedAtMs` and flushes in the background or
  ///   immediately, per policy.
  Future<SpotifyLyrics?> read(
    String trackId, {
    required String expectedConfigSignature,
    required int ttlDays,
    Iterable<LyricsDiskCache> extraSourceCaches = const [],
  }) async {
    final id = trackId.trim();
    if (id.isEmpty) return null;

    var externalEvictKeys = const <String>[];
    final result = await lock.run(() async {
      await _ensureLoadedUnlocked();
      final entry = _index[id];
      if (entry == null) return null;

      final nowMs = _now().millisecondsSinceEpoch;
      if (_isExpired(entry, nowMs: nowMs, ttlDays: ttlDays)) {
        externalEvictKeys = await _evictEntriesUnlocked([
          entry,
        ], extraSourceCaches: extraSourceCaches);
        await _writeIndexUnlocked();
        return null;
      }

      if (entry.configSignature != expectedConfigSignature) {
        return null;
      }

      final payload = await _readPayloadUnlocked(entry.fileName);
      if (payload == null) {
        _index.remove(id);
        _dirty = true;
        _scheduleFlush();
        return null;
      }
      if (payload.configSignature != expectedConfigSignature) {
        return null;
      }

      final gapMs = nowMs - entry.lastPlayedAtMs;
      if (gapMs >= immediatePersistGap.inMilliseconds) {
        _index[id] = entry.copyWith(lastPlayedAtMs: nowMs);
        _dirty = true;
        await _writeIndexUnlocked();
      } else if (gapMs >= touchThrottle.inMilliseconds) {
        _index[id] = entry.copyWith(lastPlayedAtMs: nowMs);
        _dirty = true;
        _scheduleFlush();
      }
      return payload.lyrics;
    });

    if (externalEvictKeys.isNotEmpty) {
      await _evictExternalSourceCaches(
        externalEvictKeys,
        extraSourceCaches: extraSourceCaches,
      );
    }
    return result;
  }

  /// Persists parsed lyrics (callers only call this when
  /// `resolved.cacheable == true`).
  ///
  /// Write failures (disk full, directory not writable, rename blocked) are
  /// silently dropped and never thrown to the caller.
  ///
  /// If [expectedGeneration] or [expectedTrackGeneration] is stale (concurrent
  /// clear / refetch), the write is skipped so old data isn't written back.
  /// When over the limit, extra entries are evicted synchronously by least
  /// recently played.
  Future<void> write(
    LyricsQuery query,
    SpotifyLyrics lyrics, {
    required String configSignature,
    List<String> sourceKeys = const [],
    int? expectedGeneration,
    int? expectedTrackGeneration,
    Iterable<LyricsDiskCache> extraSourceCaches = const [],
  }) async {
    final id = query.trackId.trim();
    if (id.isEmpty) return;

    var externalEvictKeys = const <String>[];
    await lock.run(() async {
      if (expectedGeneration != null && expectedGeneration != generation) {
        return;
      }
      if (expectedTrackGeneration != null &&
          expectedTrackGeneration != trackGeneration(id)) {
        return;
      }
      await _ensureLoadedUnlocked();
      final nowMs = _now().millisecondsSinceEpoch;
      final fileName = resolvedFileName(id);
      final normalizedKeys = List<String>.unmodifiable(
        sourceKeys.where((k) => k.isNotEmpty).toSet(),
      );
      final entry = SmartLyricsIndexEntry(
        trackId: id,
        fileName: fileName,
        createdAtMs: nowMs,
        lastPlayedAtMs: nowMs,
        configSignature: configSignature,
        isEmpty: lyrics.lines.isEmpty,
        sourceKeys: normalizedKeys,
      );

      final payload = jsonEncode({
        'schemaVersion': schemaVersion,
        'trackId': id,
        'createdAtMs': nowMs,
        'lastPlayedAtMs': nowMs,
        'configSignature': configSignature,
        if (normalizedKeys.isNotEmpty) 'sourceKeys': normalizedKeys,
        'lyrics': lyrics.toJson(),
      });
      try {
        await _atomicWriteString(_fileForName(fileName), payload);
      } catch (_) {
        // Disk full / the SD card holding the cache directory was removed /
        // Windows antivirus holding the file makes rename fail, etc.: a failed
        // write doesn't affect this playback (skipped silently, like
        // [LyricsDiskCache.write]); the index stays as is and the next open
        // re-parses as a miss.
        return;
      }

      _index[id] = entry;
      _pendingTouches.remove(id);

      if (_index.length > maxEntries) {
        final overflow = _selectLruOverflow(protectTrackId: id);
        if (overflow.isNotEmpty) {
          externalEvictKeys = await _evictEntriesUnlocked(
            overflow,
            extraSourceCaches: extraSourceCaches,
          );
        }
      }

      _dirty = true;
      await _writeIndexUnlocked();
    });

    if (externalEvictKeys.isNotEmpty) {
      await _evictExternalSourceCaches(
        externalEvictKeys,
        extraSourceCaches: extraSourceCaches,
      );
    }
  }

  /// Marks a track as just played: renews it in memory immediately and
  /// debounces a background index flush; never blocks playback.
  void touch(String trackId) {
    final id = trackId.trim();
    if (id.isEmpty) return;
    final nowMs = _now().millisecondsSinceEpoch;
    if (!_loaded) {
      final prev = _pendingTouches[id];
      if (prev == null || nowMs > prev) {
        _pendingTouches[id] = nowMs;
        _scheduleFlush();
      }
      return;
    }
    final existing = _index[id];
    if (existing == null) return;
    final gapMs = nowMs - existing.lastPlayedAtMs;
    if (gapMs < touchThrottle.inMilliseconds) return;
    _index[id] = existing.copyWith(lastPlayedAtMs: nowMs);
    _dirty = true;
    _scheduleFlush();
  }

  /// Flushes pending `lastPlayedAtMs` index updates to disk immediately.
  Future<void> flush() {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (!_dirty && _pendingTouches.isEmpty) return Future.value();
    final expectedGen = generation;
    return lock.run(() async {
      if (expectedGen != generation) return;
      await flushUnlocked();
    });
  }

  /// Internal flush entry for callers already holding the same [lock] (lets
  /// [CacheLocation] flush safely before moving the directory, avoiding a
  /// reentrant deadlock).
  Future<void> flushUnlocked() async {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (!_dirty && _pendingTouches.isEmpty) return;
    await _ensureLoadedUnlocked();
    if (!_dirty) return;
    await _writeIndexUnlocked();
  }

  /// Cancels a pending debounced flush timer (on `dispose`, so tests aren't
  /// left with unfinished timers).
  void cancelPendingFlush() {
    _flushTimer?.cancel();
    _flushTimer = null;
  }

  /// Deletes a single track's cache ("refetch lyrics") and invalidates that
  /// track's late writes.
  Future<void> remove(
    String trackId, {
    bool evictSourceCaches = false,
    Iterable<LyricsDiskCache> extraSourceCaches = const [],
  }) async {
    final id = trackId.trim();
    if (id.isEmpty) return;
    _trackGenerations[id] = trackGeneration(id) + 1;
    _pendingTouches.remove(id);

    var externalEvictKeys = const <String>[];
    await lock.run(() async {
      await _ensureLoadedUnlocked();
      final existing = _index.remove(id);
      final fileName = existing?.fileName ?? resolvedFileName(id);
      await _deleteFileQuietly(_fileForName(fileName));
      if (existing != null) {
        if (evictSourceCaches && existing.sourceKeys.isNotEmpty) {
          externalEvictKeys = await _evictSourceKeysForSameLockUnlocked(
            existing.sourceKeys,
            extraSourceCaches: extraSourceCaches,
          );
        }
        _dirty = true;
        await _writeIndexUnlocked();
      }
    });

    if (externalEvictKeys.isNotEmpty) {
      await _evictExternalSourceCaches(
        externalEvictKeys,
        extraSourceCaches: extraSourceCaches,
      );
    }
  }

  /// Scans for and deletes every track past the idle limit ([ttlDays]) or over
  /// the capacity cap ([maxEntries]), deleting the related external source disk
  /// caches along with them.
  Future<SmartLyricsSweepResult> sweepExpired({
    required int ttlDays,
    Iterable<LyricsDiskCache> extraSourceCaches = const [],
  }) async {
    var externalEvictKeys = const <String>[];
    final result = await lock.run(() async {
      await _ensureLoadedUnlocked();
      final nowMs = _now().millisecondsSinceEpoch;
      final toEvict = <SmartLyricsIndexEntry>[];
      for (final entry in _index.values) {
        if (_isExpired(entry, nowMs: nowMs, ttlDays: ttlDays)) {
          toEvict.add(entry);
        }
      }

      var deletedFiles = 0;
      var freedBytes = 0;
      final evictedIds = <String>{};
      final sourceKeysToEvict = <String>{};

      Future<void> evictBatch(List<SmartLyricsIndexEntry> batch) async {
        for (final entry in batch) {
          _index.remove(entry.trackId);
          evictedIds.add(entry.trackId);
          sourceKeysToEvict.addAll(entry.sourceKeys);
          final size = await _deleteFileQuietly(_fileForName(entry.fileName));
          if (size >= 0) {
            deletedFiles++;
            freedBytes += size;
          }
        }
      }

      if (toEvict.isNotEmpty) {
        await evictBatch(toEvict);
      }
      if (_index.length > maxEntries) {
        await evictBatch(_selectLruOverflow());
      }

      if (sourceKeysToEvict.isNotEmpty) {
        externalEvictKeys = await _evictSourceKeysForSameLockUnlocked(
          sourceKeysToEvict,
          extraSourceCaches: extraSourceCaches,
        );
      }

      if (evictedIds.isNotEmpty || _dirty) {
        _dirty = true;
        await _writeIndexUnlocked();
      }

      return SmartLyricsSweepResult(
        evictedTrackIds: Set.unmodifiable(evictedIds),
        deletedFiles: deletedFiles,
        freedBytes: freedBytes,
      );
    });

    if (externalEvictKeys.isNotEmpty) {
      await _evictExternalSourceCaches(
        externalEvictKeys,
        extraSourceCaches: extraSourceCaches,
      );
    }
    return result;
  }

  /// Bumps the generation and cancels the debounced flush right before the
  /// same directory is cleared externally, preventing concurrent write-backs.
  void invalidateBeforeClear() {
    generation++;
    _flushTimer?.cancel();
    _flushTimer = null;
    _pendingTouches.clear();
    _index.clear();
    _dirty = false;
    _loaded = true;
    _loadedDirectoryPath = directory.path;
  }

  /// Resets in-memory state after an external clear (e.g.
  /// `CacheLocation.clearCategory` or `LyricsDiskCache.clear` on the same
  /// directory) has finished on disk.
  void resetInMemoryAfterExternalClear() {
    invalidateBeforeClear();
  }

  /// Clears the smart cache directory and resets the in-memory index.
  Future<CacheResult> clear({Future<CacheResult> Function()? clearFiles}) {
    invalidateBeforeClear();
    return clearFiles != null
        ? clearFiles()
        : lock.run(() => CacheLocation.clearDirectory(directory.path));
  }

  bool _isExpired(
    SmartLyricsIndexEntry entry, {
    required int nowMs,
    required int ttlDays,
  }) {
    if (entry.isEmpty) {
      if (nowMs - entry.createdAtMs > emptyLyricsTtl.inMilliseconds) {
        return true;
      }
    }
    if (ttlDays > 0) {
      final ttlMs = Duration(days: ttlDays).inMilliseconds;
      if (nowMs - entry.lastPlayedAtMs > ttlMs) {
        return true;
      }
    }
    return false;
  }

  List<SmartLyricsIndexEntry> _selectLruOverflow({String? protectTrackId}) {
    final excess = _index.length - maxEntries;
    if (excess <= 0) return const [];
    final candidates =
        [
          for (final entry in _index.values)
            if (entry.trackId != protectTrackId) entry,
        ]..sort((a, b) {
          final playedCmp = a.lastPlayedAtMs.compareTo(b.lastPlayedAtMs);
          if (playedCmp != 0) return playedCmp;
          return a.createdAtMs.compareTo(b.createdAtMs);
        });
    return candidates.take(excess).toList();
  }

  Future<void> _ensureLoadedUnlocked() async {
    final currentPath = directory.path;
    if (_loaded && _loadedDirectoryPath == currentPath) {
      _applyPendingTouchesUnlocked();
      return;
    }
    _loadedDirectoryPath = currentPath;
    _index.clear();
    _dirty = false;

    final loadedFromIndex = await _tryReadIndexFileUnlocked();
    if (!loadedFromIndex) {
      await _rebuildIndexFromPayloadFilesUnlocked();
    }
    _loaded = true;
    _applyPendingTouchesUnlocked();
  }

  Future<bool> _tryReadIndexFileUnlocked() async {
    try {
      final file = _indexFile;
      if (!await file.exists()) return false;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return false;
      if (decoded['schemaVersion'] != schemaVersion) return false;
      final rawEntries = decoded['entries'];
      if (rawEntries is! Map) return false;
      for (final raw in rawEntries.values) {
        final entry = SmartLyricsIndexEntry.fromJson(raw);
        if (entry != null) {
          _index[entry.trackId] = entry;
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _rebuildIndexFromPayloadFilesUnlocked() async {
    try {
      if (!await directory.exists()) return;
      var recovered = false;
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        if (!name.startsWith(_resolvedPrefix) ||
            !name.endsWith(_resolvedSuffix)) {
          continue;
        }
        try {
          final decoded = jsonDecode(await entity.readAsString());
          if (decoded is! Map<String, dynamic>) continue;
          if (decoded['schemaVersion'] != schemaVersion) continue;
          final trackId = decoded['trackId'];
          final createdAtMs = decoded['createdAtMs'];
          final lastPlayedAtMs = decoded['lastPlayedAtMs'];
          final configSignature = decoded['configSignature'];
          final rawLyrics = decoded['lyrics'];
          if (trackId is! String ||
              trackId.isEmpty ||
              createdAtMs is! int ||
              lastPlayedAtMs is! int ||
              configSignature is! String ||
              rawLyrics is! Map) {
            continue;
          }
          final lines = rawLyrics['lines'];
          final isEmpty = lines is! List || lines.isEmpty;
          final rawKeys = decoded['sourceKeys'];
          final sourceKeys = rawKeys is List
              ? List<String>.unmodifiable(
                  rawKeys.whereType<String>().where((k) => k.isNotEmpty),
                )
              : const <String>[];
          _index[trackId] = SmartLyricsIndexEntry(
            trackId: trackId,
            fileName: name,
            createdAtMs: createdAtMs,
            lastPlayedAtMs: lastPlayedAtMs,
            configSignature: configSignature,
            isEmpty: isEmpty,
            sourceKeys: sourceKeys,
          );
          recovered = true;
        } catch (_) {}
      }
      if (recovered) {
        _dirty = true;
      }
    } catch (_) {}
  }

  void _applyPendingTouchesUnlocked() {
    if (_pendingTouches.isEmpty) return;
    final pending = Map<String, int>.from(_pendingTouches);
    _pendingTouches.clear();
    for (final entry in pending.entries) {
      final existing = _index[entry.key];
      if (existing != null && entry.value > existing.lastPlayedAtMs) {
        _index[entry.key] = existing.copyWith(lastPlayedAtMs: entry.value);
        _dirty = true;
      }
    }
  }

  Future<({SpotifyLyrics lyrics, String configSignature})?>
  _readPayloadUnlocked(String fileName) async {
    try {
      final file = _fileForName(fileName);
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return null;
      if (decoded['schemaVersion'] != schemaVersion) return null;
      final sig = decoded['configSignature'];
      final rawLyrics = decoded['lyrics'];
      if (sig is! String || rawLyrics is! Map) return null;
      final lyricsMap = rawLyrics is Map<String, dynamic>
          ? rawLyrics
          : Map<String, dynamic>.from(rawLyrics);
      return (lyrics: SpotifyLyrics.fromJson(lyricsMap), configSignature: sig);
    } catch (_) {
      return null;
    }
  }

  Future<List<String>> _evictEntriesUnlocked(
    List<SmartLyricsIndexEntry> entries, {
    Iterable<LyricsDiskCache> extraSourceCaches = const [],
  }) async {
    final keys = <String>{};
    for (final entry in entries) {
      _index.remove(entry.trackId);
      keys.addAll(entry.sourceKeys);
      await _deleteFileQuietly(_fileForName(entry.fileName));
    }
    if (keys.isEmpty) return const [];
    return _evictSourceKeysForSameLockUnlocked(
      keys,
      extraSourceCaches: extraSourceCaches,
    );
  }

  List<LyricsDiskCache> _allSourceCaches(
    Iterable<LyricsDiskCache> extraSourceCaches,
  ) {
    final result = <LyricsDiskCache>[..._sourceCaches];
    for (final cache in extraSourceCaches) {
      if (!result.contains(cache)) result.add(cache);
    }
    return result;
  }

  /// While holding this instance's [lock], directly deletes source cache files
  /// that share the same [lock], and returns the keys that must be deleted
  /// externally under a different lock after release (avoiding deadlock with
  /// a non-reentrant lock).
  Future<List<String>> _evictSourceKeysForSameLockUnlocked(
    Iterable<String> keys, {
    Iterable<LyricsDiskCache> extraSourceCaches = const [],
  }) async {
    final keyList = keys.where((k) => k.isNotEmpty).toSet().toList();
    if (keyList.isEmpty) return const [];
    final all = _allSourceCaches(extraSourceCaches);
    final visitedDirs = <String>{};
    var hasExternalLock = false;
    for (final cache in all) {
      if (identical(cache.lock, lock)) {
        if (visitedDirs.add(cache.directory.path)) {
          await cache.evictKeysUnlocked(keyList);
        }
      } else {
        hasExternalLock = true;
      }
    }
    return hasExternalLock ? keyList : const [];
  }

  Future<void> _evictExternalSourceCaches(
    List<String> keys, {
    Iterable<LyricsDiskCache> extraSourceCaches = const [],
  }) async {
    if (keys.isEmpty) return;
    final all = _allSourceCaches(extraSourceCaches);
    final visitedDirs = <String>{};
    for (final cache in all) {
      if (!identical(cache.lock, lock) &&
          visitedDirs.add(cache.directory.path)) {
        await cache.evictKeys(keys);
      }
    }
  }

  Future<void> _writeIndexUnlocked() async {
    _flushTimer?.cancel();
    _flushTimer = null;
    try {
      final data = jsonEncode({
        'schemaVersion': schemaVersion,
        'entries': {for (final e in _index.entries) e.key: e.value.toJson()},
      });
      await _atomicWriteString(_indexFile, data);
      _dirty = false;
    } catch (_) {}
  }

  void _scheduleFlush() {
    _flushTimer?.cancel();
    _flushTimer = Timer(flushDebounce, () {
      _flushTimer = null;
      unawaited(flush());
    });
  }

  Future<void> _atomicWriteString(File target, String content) async {
    await directory.create(recursive: true);
    final baseName = target.uri.pathSegments.last;
    final tmp = File(
      '${directory.path}${Platform.pathSeparator}.tmp_${++_tmpSeq}_$baseName',
    );
    try {
      await tmp.writeAsString(content, flush: true);
      await tmp.rename(target.path);
    } finally {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
    }
  }

  /// Deletes a file quietly; returns the bytes freed, or -1 if the file doesn't
  /// exist or deletion failed.
  Future<int> _deleteFileQuietly(File file) async {
    try {
      if (!await file.exists()) return -1;
      final size = await file.length();
      await file.delete();
      return size;
    } catch (_) {
      return -1;
    }
  }
}
