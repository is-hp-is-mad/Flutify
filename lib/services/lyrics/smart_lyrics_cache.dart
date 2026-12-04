import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../../models/lyrics.dart';
import '../../models/lyrics_query.dart';
import '../cache/cache_location.dart';
import 'lyrics_disk_cache.dart';

/// 一次智能歌词过期扫描的结果。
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

/// 智能歌词索引中的单曲元数据条目。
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

/// 智能持久化歌词缓存（按曲目 ID 落盘完整解析后的 [SpotifyLyrics] + 闲置 TTL 自动淘汰）。
///
/// 设计要点：
/// - 所有文件扁平存放在 [directory]（与 [CacheLocation.transferDirectory] /
///   [CacheLocation.clearDirectory] 100% 兼容，无子目录）：
///   - `smart_lyrics_index.json`：轻量索引（`trackId` / `lastPlayedAtMs` /
///     `createdAtMs` / `configSignature` / `sourceKeys`），冷启动单文件秒加载；
///   - `resolved_<sha1(trackId)>.json`：完整 [SpotifyLyrics]（含逐字 `wordTimings`、
///     伴唱、对唱对齐、译文、发音、词曲署名）与自包含元数据（索引损坏时可自动重建）。
/// - **零重复网络请求**：设置签名一致且未过期时直接磁盘命中（`< 2ms`）；
/// - **按播放活跃度自动清理**：每次播放曲目刷新 `lastPlayedAtMs`（防抖后台写索引，不阻塞播放）；
///   启动 / 调整期限 / 周期扫描时删除超过闲置天数的曲目，同时联动删除关联的外部来源缓存
///   （AMLL / LRCLIB / QQ / 网易云）；
/// - **安全上限**：默认最多保留 [defaultMaxEntries]（2000）首，超限时按最久未播放（LRU）淘汰；
/// - **确定无歌词短 TTL**：`lines.isEmpty` 且 `cacheable == true` 的确定无歌词结果按
///   [emptyLyricsTtl]（3 天）缓存，既避免反复轰炸接口，也能在新歌补齐歌词后自动重新获取；
///   网络错误等 `cacheable == false` 结果绝不落盘。
class SmartLyricsCache {
  static const int schemaVersion = 1;
  static const int defaultMaxEntries = 2000;
  static const Duration defaultEmptyLyricsTtl = Duration(days: 3);
  static const Duration defaultFlushDebounce = Duration(seconds: 1);

  /// 两次 `touch` 间隔小于该值时不重复触发磁盘写索引。
  static const Duration defaultTouchThrottle = Duration(seconds: 60);

  /// 距离上次记录播放超过该时长时，`read()` 命中即刻刷盘，确保活跃续期不会因突然退出丢失。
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

  /// 清空整库时递增，作废清空前发出的滞后写入与刷盘。
  int generation = 0;

  /// 单曲重新获取时递增，仅作废该曲目的滞后写入。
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

  /// 附加关联的来源磁盘缓存（去重），供过期 / LRU 淘汰时联动删除原始 `.lrc` 缓存。
  void attachSourceCaches(Iterable<LyricsDiskCache> caches) {
    for (final cache in caches) {
      if (!_sourceCaches.contains(cache)) {
        _sourceCaches.add(cache);
      }
    }
  }

  /// 当前已加载索引中的缓存曲目数（同步只读，供设置页实时展示）。
  int get countSync => _index.length;

  /// 当前已加载索引中的曲目 ID 只读视图。
  Set<String> get cachedTrackIds => Set.unmodifiable(_index.keys);

  /// 读取某首歌在索引中的元数据快照（便于测试与诊断）。
  SmartLyricsIndexEntry? entrySync(String trackId) => _index[trackId];

  int trackGeneration(String trackId) => _trackGenerations[trackId] ?? 0;

  static String resolvedFileName(String trackId) =>
      '$_resolvedPrefix${sha1.convert(utf8.encode(trackId))}$_resolvedSuffix';

  File _fileForName(String name) =>
      File('${directory.path}${Platform.pathSeparator}$name');

  File get _indexFile => _fileForName(indexFileName);

  /// 异步加载磁盘索引（幂等；若缓存目录通过 [directoryProvider] 迁移或 [forceReload] 为 true 时自动重载）。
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

  /// 读取单曲持久化歌词。
  ///
  /// - 配置签名不匹配时返回 null（不删除文件，由上层重新解析后覆盖）；
  /// - 已超过闲置 TTL（或空歌词短 TTL）时立即清理该曲目的解析缓存与来源缓存并返回 null；
  /// - 命中时更新 `lastPlayedAtMs` 并按策略后台 / 即时刷盘。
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
        externalEvictKeys = await _evictEntriesUnlocked(
          [entry],
          extraSourceCaches: extraSourceCaches,
        );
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

  /// 持久化已解析歌词（仅在 `resolved.cacheable == true` 时由调用方调用）。
  ///
  /// 写盘失败（磁盘满、目录不可写、重命名被占用）静默放弃，不抛给调用方。
  ///
  /// 若 [expectedGeneration] 或 [expectedTrackGeneration] 已过期（并发清库 / 重新获取），
  /// 放弃写入以免旧数据回填。超额时同步按最久未播放淘汰多余条目。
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
        // 磁盘写满 / 缓存目录所在 SD 卡被移除 / Windows 杀软占用导致 rename 失败等：
        // 落盘失败不影响本次播放（与 [LyricsDiskCache.write] 一致静默跳过），索引保持原样，
        // 下次打开按未命中重新解析。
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

  /// 标记某首曲目刚刚播放：内存立即续期，并防抖后台刷新索引，绝不阻塞播放。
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

  /// 将挂起的 `lastPlayedAtMs` 索引更新立即刷盘。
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

  /// 调用方已持有同一 [lock] 时的内部刷盘入口（供 [CacheLocation] 迁移目录前安全落盘，避免重入死锁）。
  Future<void> flushUnlocked() async {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (!_dirty && _pendingTouches.isEmpty) return;
    await _ensureLoadedUnlocked();
    if (!_dirty) return;
    await _writeIndexUnlocked();
  }

  /// 取消尚未触发的防抖刷盘计时器（`dispose` 时防止测试残留未完成计时器）。
  void cancelPendingFlush() {
    _flushTimer?.cancel();
    _flushTimer = null;
  }

  /// 删除单曲缓存（「重新获取歌词」），同时作废该曲目的滞后写入。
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

  /// 扫描并删除所有超过闲置期限（[ttlDays]）或超出容量上限（[maxEntries]）的曲目，
  /// 同步联动删除关联的外部来源磁盘缓存。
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

  /// 在外部即将清空同一目录前同步递增代次并取消防抖刷盘，防止并发回填。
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

  /// 外部（如 `CacheLocation.clearCategory` 或同目录 `LyricsDiskCache.clear`）已清完磁盘后重置内存状态。
  void resetInMemoryAfterExternalClear() {
    invalidateBeforeClear();
  }

  /// 清空智能缓存所在目录并重置内存索引。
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
    final candidates = [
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

  /// 在持有本实例 [lock] 时直接删除共享同一 [lock] 的来源缓存文件，
  /// 并返回仍需在释放锁后由外部不同锁删除的键集合（避免非可重入锁死锁）。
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
      if (!identical(cache.lock, lock) && visitedDirs.add(cache.directory.path)) {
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
        'entries': {
          for (final e in _index.entries) e.key: e.value.toJson(),
        },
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

  /// 静默删除文件；返回释放字节数，文件不存在或失败时返回 -1。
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
