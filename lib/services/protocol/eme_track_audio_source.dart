import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../../core/utils/spotify_id.dart';
import '../../models/audio_playback_info.dart';
import '../audio/audio_engine.dart';
import '../auth/client_profile.dart';
import '../cache/cache_location.dart';
import '../eme/fairplay.dart';
import '../eme/segmented_download.dart';
import '../eme/streaming_download.dart';
import '../network/http2_client.dart';
import '../playback/playback_start_trace.dart';
import 'audio_cache_store.dart';
import 'http_range_audio.dart';
import 'storage_resolver.dart';
import 'track_audio_loader.dart';
import 'track_metadata.dart';
import 'track_playback_media.dart';

/// Streaming download handle: [readyForPlayback] completes once enough bytes
/// to start playback are available.
class _StreamingDownloadHandle {
  final Completer<void> _ready = Completer<void>();
  Future<void> get readyForPlayback => _ready.future;
  final Completer<void> _done = Completer<void>();
  Future<void> get done => _done.future;

  _StreamingDownloadHandle() {
    // It may fail before playback can start, when no LoadedAudio consumer is
    // listening for the completion signal yet.
    done.ignore();
  }
}

/// EME (Widevine) track audio source: track-playback for the MP4 → sneaktables
/// for the HLS manifest → storage-resolve to download the encrypted m4a →
/// handed to the EME engine (WebView2) to decrypt and play.
///
/// The only track audio source in production.
/// Output (encrypted m4a + manifest) is cached in [cacheDirectory]/eme_audio
/// and reused per file_id.
class EmeTrackAudioSource
    implements TrackAudioSource, WarmableAudioSource, AudioCacheStore {
  final Future<String> Function() accessToken;
  final Duration? setupTimeout;
  final Future<String> Function()? clientToken;
  final String _cacheDirectory;
  final String Function()? cacheDirectoryProvider;
  final String? Function()? playingPath;
  final Set<String> _loadingPaths = {};
  final Map<String, DateTime> _recentPaths = {};
  final CacheLock _cacheLock;
  Timer? _trimTimer;
  Future<void>? _trimming;
  bool _trimRequested = false;
  bool _disposed = false;

  /// Keeps only the next track's resolved audio, so skipping doesn't request
  /// track-playback / HLS again.
  LoadedAudio? _prefetchedAudio;
  int _prefetchGeneration = 0;

  bool isCacheFileInUse(String path) {
    var audio = path;
    for (final suffix in const ['.done', '.part', _manifestSuffix]) {
      if (path.endsWith(suffix)) {
        audio = path.substring(0, path.length - suffix.length);
      }
    }
    final current = playingPath?.call();
    _recentPaths.removeWhere((_, until) => until.isBefore(DateTime.now()));
    return (current != null && p.equals(audio, current)) ||
        (_prefetchedAudio != null && p.equals(audio, _prefetchedAudio!.path)) ||
        _loadingPaths.contains(audio) ||
        _recentPaths.containsKey(audio) ||
        StreamingDownloads.of(audio) != null;
  }

  String get cacheDirectory =>
      cacheDirectoryProvider?.call() ?? _cacheDirectory;
  final http.Client _client;

  /// Whether the web login (sp_dc) is ready; not checked when null.
  /// The real Widevine keys for the EME path depend on a web token (minted from
  /// sp_dc); without sp_dc, even a full download would only fail at the license
  /// step, so it's blocked up front before downloading.
  final bool Function()? webSessionReady;

  /// Headers of the client that owns [accessToken]; null means the web player.
  final Map<String, String> Function()? clientHeaders;

  int _maxCacheBytes = 512 * 1024 * 1024;

  /// Loads in progress (merged per track).
  final Map<String, Future<LoadedAudio>> _inFlight = {};

  /// Streaming downloads in progress (merged per target cache file path, so
  /// different trackIds sharing one file_id don't write the same file
  /// concurrently).
  final Map<String, _StreamingDownloadHandle> _inFlightByPath = {};

  EmeTrackAudioSource({
    required this.accessToken,
    this.clientToken,
    this.setupTimeout,
    required this._cacheDirectory,
    this.cacheDirectoryProvider,
    this.playingPath,
    CacheLock? cacheLock,
    this.webSessionReady,
    this.clientHeaders,
    http.Client? client,
  }) : _cacheLock = cacheLock ?? CacheLock(),
       _client = client ?? appHttpClient();

  Future<Map<String, String>> _headers() async {
    // Either may need a round trip when it has expired: renew them together
    final client = clientToken?.call();
    client?.ignore();
    final token = await accessToken();
    final h = <String, String>{
      'Authorization': 'Bearer $token',
      // Same identity as the login token; track-playback / sneaktables check
      // that token and client match
      ...clientHeaders?.call() ??
          {
            'User-Agent': SpotifyClientProfile.web.userAgent,
            ...SpotifyClientProfile.web.headers,
          },
    };
    if (client != null) h['client-token'] = await client;
    return h;
  }

  Directory get _dir =>
      Directory('$cacheDirectory${Platform.pathSeparator}eme_audio');

  File _cacheFile(String fileIdHex) =>
      File('${_dir.path}${Platform.pathSeparator}$fileIdHex.m4a');

  /// The HLS manifest is kept beside the audio it describes: it holds the
  /// same content for as long as the file does, and fetching it again would
  /// be the slowest step of playing a cached song.
  static const String _manifestSuffix = '.m3u8';

  static File _manifestFile(File audio) =>
      File('${audio.path}$_manifestSuffix');

  static Future<String?> _cachedManifest(File audio) async {
    final file = _manifestFile(audio);
    try {
      if (!file.existsSync()) return null;
      final text = await file.readAsString();
      return text.startsWith('#EXTM3U') ? text : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _storeManifest(File audio, String text) async {
    if (!text.startsWith('#EXTM3U')) return;
    try {
      // Renamed into place, so a half-written file is never read
      final part = File('${audio.path}$_manifestSuffix.part');
      await part.writeAsString(text);
      await part.rename(_manifestFile(audio).path);
    } catch (_) {
      // Only costs one more request next time
    }
  }

  /// What Spotify answered for recently played tracks. Used only when the
  /// whole song is already cached; the license still decides whether it may
  /// be played.
  final Map<String, ({TrackPlaybackMedia media, DateTime at, DateTime? used})>
  _knownMedia = {};
  static const Duration _knownMediaLifetime = Duration(hours: 1);
  static const int _maxKnownMedia = 200;

  /// Opened again this soon after a reuse: most likely a retry, which should
  /// get a new answer.
  static const Duration _knownMediaRetry = Duration(seconds: 20);

  TrackPlaybackMedia? _reuseMedia(String trackId) {
    final known = _knownMedia[trackId];
    if (known == null) return null;
    final now = DateTime.now();
    final used = known.used;
    if (now.difference(known.at) > _knownMediaLifetime ||
        (used != null && now.difference(used) < _knownMediaRetry)) {
      _knownMedia.remove(trackId);
      return null;
    }
    final file = _select(known.media);
    if (file == null || !_isComplete(_cacheFile(file.fileIdHex))) return null;
    _knownMedia[trackId] = (media: known.media, at: known.at, used: now);
    return known.media;
  }

  void _rememberMedia(String trackId, TrackPlaybackMedia media) {
    _knownMedia.remove(trackId);
    _knownMedia[trackId] = (media: media, at: DateTime.now(), used: null);
    if (_knownMedia.length > _maxKnownMedia) {
      _knownMedia.remove(_knownMedia.keys.first);
    }
  }

  static PlaybackFile? _select(TrackPlaybackMedia media) =>
      useFairPlay ? media.selectCbcsForFairPlay() : media.selectForFree();

  static bool _isComplete(File audio) =>
      audio.existsSync() &&
      File('${audio.path}.done').existsSync() &&
      audio.lengthSync() > 0;

  @override
  void warmUp(String trackIdOrUri) {
    if (_disposed ||
        trackIdOrUri.contains(':episode:') ||
        trackIdOrUri.contains('/episode/')) {
      return;
    }
    // The real open joins this one (see [_inFlight])
    open(trackIdOrUri).ignore();
  }

  @override
  Future<LoadedAudio> open(
    String trackIdOrUri, {
    void Function(double progress)? progress,
  }) => _loadUri(trackIdOrUri, progress, streaming: true);

  @override
  Future<LoadedAudio> load(
    String trackIdOrUri, {
    void Function(double progress)? progress,
  }) async {
    final audio = await _loadUri(trackIdOrUri, progress, streaming: false);
    await audio.downloadComplete;
    return audio;
  }

  Future<LoadedAudio> _loadUri(
    String trackIdOrUri,
    void Function(double)? progress, {
    required bool streaming,
  }) {
    final id = SpotifyId.fromUri(trackIdOrUri);
    final episode =
        trackIdOrUri.startsWith('spotify:episode:') ||
        trackIdOrUri.contains('/episode/');
    // Still check the existing web login prerequisite before reusing a
    // prefetched / in-progress download.
    if (!episode && webSessionReady?.call() == false) {
      return Future.error(
        const TrackPlaybackException(
          TrackPlaybackFailure.webSignInRequired,
          '全曲播放需要先完成 Web 登录',
        ),
      );
    }
    final key =
        '${_dir.path}:eme:${episode ? 'episode' : 'track'}:${id.toBase62()}:${episode && streaming}';
    final prepared = _prefetchedAudio;
    if (!episode && prepared?.trackId == id.toBase62()) {
      final download = StreamingDownloads.of(prepared!.path);
      if (p.equals(p.dirname(prepared.path), _dir.path) &&
          prepared.file.existsSync() &&
          prepared.file.lengthSync() > 0 &&
          ((download != null && download.error == null) ||
              File('${prepared.path}.done').existsSync())) {
        progress?.call(1);
        return Future.value(prepared);
      }
      _prefetchedAudio = null;
    }
    return _inFlight.putIfAbsent(key, () async {
      LoadedAudio? audio;
      try {
        audio = await _load(
          id,
          progress,
          episode: episode,
          streaming: streaming,
        );
        // The first segment being ready doesn't mean the download is done: keep
        // merging on-demand and prefetch so the same file isn't reopened and
        // truncated.
        unawaited(
          audio.downloadComplete?.then<void>(
            (_) {
              _inFlight.remove(key);
            },
            onError: (Object _) {
              _inFlight.remove(key);
            },
          ),
        );
        return audio;
      } finally {
        if (audio?.downloadComplete == null) unawaited(_inFlight.remove(key));
      }
    });
  }

  // Only short, read-only setup operations have a deadline. A late response
  // cannot start a download or replace the source selected by a newer play.
  Future<T> _setup<T>(Future<T> Function() request) async {
    final limit = setupTimeout;
    if (limit == null) return request();
    for (var attempt = 0; ; attempt++) {
      try {
        return await request().timeout(limit);
      } catch (e) {
        if (e is! TimeoutException &&
            !(e is http.ClientException &&
                e.message.toLowerCase().contains('timeout error'))) {
          rethrow;
        }
        if (attempt > 0) {
          // The provider has a longer retry budget for connection loss.
          // Do not multiply these two timeouts by that budget.
          throw StateError('播放信息请求连续两次超时');
        }
        debugPrint('[eme-src] 播放信息请求超时，重试一次');
      }
    }
  }

  Future<LoadedAudio> _load(
    SpotifyId id,
    void Function(double progress)? progress, {
    required bool episode,
    required bool streaming,
  }) async {
    final trackId = id.toBase62();
    debugPrint('[eme-src] 开始加载 $trackId');
    // 1) track-playback for the MP4 file list
    progress?.call(0.05);
    final TrackPlaybackMedia media;
    try {
      final known = episode ? null : _reuseMedia(trackId);
      media =
          known ??
          await _setup(
            () => fetchTrackPlaybackMedia(
              'spotify:${episode ? 'episode' : 'track'}:$trackId',
              headers: _headers,
              client: _client,
            ),
          );
      if (!episode && known == null) _rememberMedia(trackId, media);
      debugPrint(
        '[eme-src] track-playback ${known == null ? 'OK' : '沿用'}，'
        'MP4 文件 ${media.mp4Files.length} 个',
      );
      PlaybackStartTrace.mark(trackId, '曲目信息');
    } catch (e) {
      debugPrint('[eme-src] track-playback 失败: $e');
      throw TrackPlaybackException(
        TrackPlaybackFailure.network,
        '获取曲目播放信息失败',
        e,
      );
    }
    if (episode && media.externalUrls.isNotEmpty) {
      Object? lastError;
      for (final url in media.externalUrls) {
        try {
          final audio = await HttpRangeAudio.open(_client, url);
          final dest = File(
            '${_dir.path}${Platform.pathSeparator}episode-${id.toBase62()}.mp3',
          );
          if (!streaming) {
            _loadingPaths.add(dest.path);
            final part = File('${dest.path}.part');
            try {
              await dest.parent.create(recursive: true);
              if (!dest.existsSync() || dest.lengthSync() != audio.length) {
                final sink = part.openWrite();
                try {
                  await sink.addStream(audio.read(0));
                } finally {
                  await sink.close();
                }
                if (dest.existsSync()) dest.deleteSync();
                await part.rename(dest.path);
              }
              await dest.setLastModified(DateTime.now());
              _recentPaths[dest.path] = DateTime.now().add(
                const Duration(minutes: 2),
              );
            } finally {
              if (part.existsSync()) part.deleteSync();
              _loadingPaths.remove(dest.path);
              unawaited(trimCache());
            }
          }
          progress?.call(1);
          return LoadedAudio(
            file: dest,
            playbackInfo: const AudioPlaybackInfo(format: 'file_urls_external'),
            source: TrackAudioFile(
              fileId: Uint8List(0),
              format: AudioFileFormat.mp3_160,
            ),
            durationMs: media.durationMs,
            trackId: id.toBase62(),
            stream: streaming ? audio : null,
          );
        } catch (error) {
          lastError = error;
        }
      }
      if (media.mp4Files.isEmpty) {
        throw TrackPlaybackException(
          TrackPlaybackFailure.network,
          '播客音频加载失败',
          lastError,
        );
      }
    }
    if (episode && webSessionReady?.call() == false) {
      throw const TrackPlaybackException(
        TrackPlaybackFailure.webSignInRequired,
        '此播客需要先完成 Web 登录',
      );
    }
    final file = _select(media);
    if (file == null) {
      throw TrackPlaybackException(
        TrackPlaybackFailure.unavailable,
        episode ? '这集播客没有可用的音频文件' : '这首歌没有可用的 DRM 音频文件',
      );
    }
    debugPrint(
      '[eme-src] 选定 file_id=${file.fileIdHex.length > 16 ? file.fileIdHex.substring(0, 16) : file.fileIdHex}… br=${file.bitrate} group=${file.formatKey}',
    );

    // 2) sneaktables for the HLS manifest while storage-resolve gets the CDN
    //    URLs (independent, so running them in parallel saves a round trip)
    progress?.call(0.15);
    final dest = _cacheFile(file.fileIdHex);
    _loadingPaths.add(dest.path);
    var handedOff = false;
    try {
      final doneMarker = File('${dest.path}.done');
      final complete = _isComplete(dest);
      final cdnUrls = complete
          ? null
          : _setup(
              () => resolveAudioStorage(
                fileIdHex: file.fileIdHex,
                headers: _headers,
                client: _client,
              ),
            ).then((r) => r.cdnUrls);
      cdnUrls
          ?.ignore(); // Unawaited if the manifest fails; avoid unhandled error
      final String m3u8;
      try {
        final cached = await _cachedManifest(dest);
        m3u8 =
            cached ??
            await _setup(
              () => fetchHlsManifest(
                file.fileIdHex,
                headers: _headers,
                client: _client,
              ),
            );
        // A new download stores it once the audio is complete
        if (cached == null && complete) await _storeManifest(dest, m3u8);
        debugPrint(
          '[eme-src] HLS 清单 ${cached == null ? 'OK' : '沿用'}（${m3u8.length} 字符）',
        );
        PlaybackStartTrace.mark(trackId, '播放清单');
      } catch (e) {
        debugPrint('[eme-src] HLS 清单失败: $e');
        throw TrackPlaybackException(
          TrackPlaybackFailure.network,
          '获取播放清单失败',
          e,
        );
      }

      // 3) Download the encrypted m4a: use a complete cache hit directly;
      //    otherwise download in the background and return once the init
      //    segment is ready (streaming start)
      Future<void>? downloadComplete;
      if (cdnUrls != null) {
        progress?.call(0.25);
        // Background download; returns once the init segment + first segment
        // are ready, and the rest plays while downloading
        final dl = _startStreamingDownload(
          cdnUrls,
          dest,
          doneMarker,
          m3u8,
          progress,
        );
        downloadComplete = dl.done;
        await dl.readyForPlayback; // Wait until enough bytes to start playback
        debugPrint('[eme-src] init 段就绪，流式起播（后台继续下载）');
        PlaybackStartTrace.mark(trackId, '首段音频');
      } else {
        debugPrint('[eme-src] 缓存命中 ${dest.path}');
        // The modified time records the last play rather than the first
        // download, for LRU eviction (.done is updated too so it isn't evicted
        // before the .m4a).
        final now = DateTime.now();
        try {
          await dest.setLastModified(now);
        } catch (_) {}
        for (final file in [doneMarker, _manifestFile(dest)]) {
          try {
            await file.setLastModified(now);
          } catch (_) {}
        }
      }
      progress?.call(1.0);

      handedOff = true;
      return LoadedAudio(
        playbackInfo: AudioPlaybackInfo(
          bitrate: file.bitrate > 0 ? file.bitrate : null,
          format: file.format > 0 ? file.format : null,
        ),
        file: dest,
        source: TrackAudioFile(
          fileId: _hexToBytes(file.fileIdHex),
          format: AudioFileFormat.aac48,
        ),
        durationMs: media.durationMs > 0 ? media.durationMs : null,
        trackId: id.toBase62(),
        downloadComplete: downloadComplete,
        emeContent: EmeTrackContent(
          m4aPath: dest.path,
          m3u8: m3u8,
          fileIdHex: file.fileIdHex,
        ),
      );
    } finally {
      _loadingPaths.remove(dest.path);
      // Covers the handoff between loader completion and engine adoption.
      if (handedOff) {
        _recentPaths[dest.path] = DateTime.now().add(
          const Duration(minutes: 2),
        );
      }
      unawaited(trimCache());
    }
  }

  /// Starts a streaming download: writes [dest] sequentially in the
  /// background, and [readyForPlayback] completes once the init segment +
  /// first segment are ready. Progress is registered with
  /// [StreamingDownloads] so the EME player's local server can wait on ranges.
  _StreamingDownloadHandle _startStreamingDownload(
    Future<List<String>> cdnUrls,
    File dest,
    File doneMarker,
    String m3u8,
    void Function(double)? progress,
  ) {
    final existing = _inFlightByPath[dest.path];
    if (existing != null) return existing;
    final handle = _StreamingDownloadHandle();
    _inFlightByPath[dest.path] = handle;
    final registration = StreamingDownloads.begin(dest.path);
    () async {
      try {
        final urls = await cdnUrls;
        debugPrint('[eme-src] storage-resolve 得 ${urls.length} 个 CDN');
        if (urls.isEmpty) throw StateError('无可用 CDN');
        // Multi-connection segments: assigned in offset order, so the
        // contiguous bytes from the start grow fastest; reporting matches the
        // sequential download
        await SegmentedDownload(
          client: _client,
          urls: urls,
          dest: dest,
          headers: {'User-Agent': SpotifyClientProfile.web.userAgent},
          // Smaller first segment: starting playback only needs the init
          // segment + first media segment
          segmentBytes: _kFirstBytes,
          connections: 2,
          onContiguous: (got, total) {
            registration.expectedTotal = total;
            registration.report(got);
            if (!handle._ready.isCompleted && got >= _bytesToStart) {
              handle._ready.complete();
            }
            if (total > 0) progress?.call(0.25 + 0.75 * got / total);
            _scheduleTrim(const Duration(seconds: 1));
          },
        ).run();
        await _storeManifest(dest, m3u8);
        // Done: write the .done marker
        await doneMarker.writeAsString('${dest.lengthSync()}');
        if (!handle._ready.isCompleted) handle._ready.complete();
        registration.finish();
        handle._done.complete();
        debugPrint('[eme-src] 下载完成 ${dest.lengthSync()}B');
      } catch (e) {
        debugPrint('[eme-src] 流式下载失败: $e');
        registration.finish(e);
        handle._done.completeError(e);
        if (!handle._ready.isCompleted) {
          handle._ready.completeError(
            TrackPlaybackException(
              TrackPlaybackFailure.network,
              '音频下载失败，请检查网络后重试',
              e,
            ),
          );
        }
      } finally {
        if (identical(_inFlightByPath[dest.path], handle)) {
          _inFlightByPath.remove(dest.path);
        }
        StreamingDownloads.end(dest.path);
        unawaited(trimCache());
      }
    }();
    return handle;
  }

  /// The init segment (1338 B) and the first media segment (about 160 KB).
  static const int _kFirstBytes = 256 * 1024;

  /// Bytes to wait for before the song is handed to the player.
  ///
  /// The Widevine players set themselves up while the first segment is still
  /// coming in: the local server passes it on as it arrives (see
  /// EmeLoopbackServer), so the init segment is enough proof that the
  /// download works. WebKit's native HLS (FairPlay) is only ever given
  /// complete segments, so there they have to be complete.
  static int get _bytesToStart => useFairPlay ? _kFirstBytes : 2 * 1024;

  static Uint8List _hexToBytes(String hex) {
    final out = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  @override
  Future<void> prefetch(String trackIdOrUri) async {
    // Long episodes are read on demand; do not download the next whole episode.
    if (_disposed ||
        trackIdOrUri.contains(':episode:') ||
        trackIdOrUri.contains('/episode/')) {
      return;
    }
    final generation = ++_prefetchGeneration;
    try {
      final audio = await open(trackIdOrUri);
      if (!_disposed && generation == _prefetchGeneration) {
        _prefetchedAudio = audio;
      }
      await audio.downloadComplete;
    } catch (_) {
      if (generation == _prefetchGeneration) _prefetchedAudio = null;
    }
  }

  // ---------------------------------------------------------------------------
  // AudioCacheStore (the "Storage" group in settings)
  // ---------------------------------------------------------------------------

  @override
  int get maxCacheBytes => _maxCacheBytes;

  @override
  set maxCacheBytes(int value) {
    _maxCacheBytes = value < 0 ? 0 : value;
    unawaited(trimCache());
  }

  List<File> _files() {
    final dir = _dir;
    if (!dir.existsSync()) return const [];
    return dir.listSync(followLinks: false).whereType<File>().toList();
  }

  @override
  Future<int> sizeBytes() async {
    await trimCache();
    try {
      var total = 0;
      await for (final e in _dir.list(followLinks: false)) {
        if (e is File) total += await e.length();
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  @override
  Future<int> clear() async {
    var freed = 0;
    try {
      for (final f in _files()) {
        if (isCacheFileInUse(f.path)) continue;
        try {
          final size = f.lengthSync();
          f.deleteSync();
          freed += size;
        } catch (_) {}
      }
    } catch (_) {}
    return freed;
  }

  void _scheduleTrim(Duration delay) {
    if (_disposed || _trimTimer != null) return;
    _trimTimer = Timer(delay, () {
      _trimTimer = null;
      unawaited(trimCache());
    });
  }

  /// Triggered by downloads, cache hits, startup and limit changes; keeps
  /// retrying while files in use temporarily keep it over the limit.
  Future<void> trimCache() {
    if (_disposed) return Future.value();
    _trimRequested = true;
    return _trimming ??= _cacheLock
        .run(() async {
          do {
            _trimRequested = false;
            var total = 0;
            try {
              final files = <({File file, int size, DateTime used})>[];
              if (!await _dir.exists()) return;
              await for (final entry in _dir.list(followLinks: false)) {
                if (entry is! File) continue;
                try {
                  final stat = await entry.stat();
                  total += stat.size;
                  files.add((
                    file: entry,
                    size: stat.size,
                    used: stat.modified,
                  ));
                } catch (_) {}
              }
              files.sort((a, b) => a.used.compareTo(b.used));
              for (final item in files) {
                if (total <= _maxCacheBytes) break;
                if (isCacheFileInUse(item.file.path)) continue;
                try {
                  // Do not yield between the in-use check and unlink: a loader may
                  // otherwise adopt this path while the async delete is pending.
                  item.file.deleteSync();
                  total -= item.size;
                } catch (_) {}
              }
            } catch (error) {
              debugPrint('[eme-src] 缓存淘汰失败: $error');
            } finally {
              if (total > _maxCacheBytes) {
                _scheduleTrim(const Duration(seconds: 15));
              }
            }
          } while (_trimRequested && !_disposed);
        })
        .whenComplete(() {
          _trimming = null;
        });
  }

  void dispose() {
    _disposed = true;
    ++_prefetchGeneration;
    _prefetchedAudio = null;
    _trimTimer?.cancel();
    _client.close();
  }
}
