import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../../core/utils/spotify_id.dart';
import '../../models/audio_playback_info.dart';
import '../auth/playplay_desktop_auth_service.dart';
import '../auth/spotify_auth_service.dart';
import '../cache/cache_location.dart';
import '../network/http2_client.dart';
import '../playplay/playplay_native_ffi.dart';
import 'audio_cache_store.dart';
import 'eme_track_audio_source.dart';
import 'playplay_progressive_audio.dart';
import 'track_audio_loader.dart';
import 'track_metadata.dart';

/// Pure-Rust PlayPlay v5 + hardware AES-128-CTR track audio source.
///
/// Replaces WebView2 / Widevine EME for music tracks:
/// 1. Resolves track Ogg Vorbis `file_id` via `extended-metadata/v0/extended-metadata`
/// 2. Requests PlayPlay v5 `obfuscated_key` via `POST /playplay/v1/key/{file_id}`
/// 3. Extracts 16B plaintext AES-128 key `K0` in pure Rust (`PlayPlayNativeFfi`)
/// 4. Downloads encrypted Ogg from `storage-resolve/v2` CDN & decrypts in ~4 ms
///    via pure-Rust `AES-128-CTR`, stripping the 0xA7 Spotify Ogg header
/// 5. Hands standard `.ogg` [File] (`emeContent: null`) directly to Flutify's
///    native `just_audio` / `media_kit` (libmpv) engine.
///
/// Automatically falls back to [fallback] ([EmeTrackAudioSource]) for podcasts
/// or if Desktop PlayPlay credentials are not yet authorized.
class PlayPlayTrackAudioSource
    implements TrackAudioSource, WarmableAudioSource, AudioCacheStore {
  static const String _spclientHost = 'https://spclient.wg.spotify.com';
  static const List<String> _headFileHosts = [
    'https://heads-fa-tls13.spotifycdn.com/head/',
    'https://heads-fa.spotify.com/head/',
  ];
  static const int _spotifyOggHeaderSize = 0xA7;
  static final Uint8List _playPlayToken = Uint8List.fromList([
    0x02,
    0x5E,
    0xE5,
    0x0F,
    0x4D,
    0x14,
    0x89,
    0xD0,
    0x24,
    0x01,
    0x28,
    0x6D,
    0xF8,
    0x3F,
    0x03,
    0x32,
  ]);

  final PlayPlayDesktopAuthService desktopAuth;
  final SpotifyAuthService? authService;
  final EmeTrackAudioSource fallback;
  final bool Function()? useDesktopApi;
  final bool Function()? debugSaveOgg;
  final Directory Function()? debugOggDirectoryProvider;
  final http.Client _client;
  final String cacheDirectory;
  final String Function()? cacheDirectoryProvider;
  final CacheLock _cacheLock;

  final Map<String, Future<LoadedAudio>> _inFlight = {};
  final Set<String> _loadingPaths = {};
  int _maxCacheBytes = 512 * 1024 * 1024;

  PlayPlayTrackAudioSource({
    required this.desktopAuth,
    this.authService,
    required this.fallback,
    required this.cacheDirectory,
    this.useDesktopApi,
    this.debugSaveOgg,
    this.debugOggDirectoryProvider,
    this.cacheDirectoryProvider,
    CacheLock? cacheLock,
    http.Client? client,
  }) : _cacheLock = cacheLock ?? CacheLock(),
       _client = client ?? appHttpClient();

  String get _rootDir => cacheDirectoryProvider?.call() ?? cacheDirectory;
  Directory get _dir =>
      Directory('$_rootDir${Platform.pathSeparator}playplay_audio');

  File _cacheFile(String fileIdHex) =>
      File('${_dir.path}${Platform.pathSeparator}$fileIdHex.ogg');

  bool isCacheFileInUse(String path) =>
      _loadingPaths.contains(path) || fallback.isCacheFileInUse(path);

  @override
  int get maxCacheBytes => _maxCacheBytes;

  @override
  set maxCacheBytes(int bytes) {
    _maxCacheBytes = bytes;
    fallback.maxCacheBytes = bytes;
  }

  @override
  Future<int> sizeBytes() async {
    var total = await fallback.sizeBytes();
    if (_dir.existsSync()) {
      await for (final e in _dir.list(followLinks: false)) {
        if (e is File) total += await e.length();
      }
    }
    final debugDir = _debugOggDir;
    if (debugDir.existsSync() && !p.equals(debugDir.path, _dir.path)) {
      await for (final e in debugDir.list(followLinks: false)) {
        if (e is File) total += await e.length();
      }
    }
    return total;
  }

  @override
  Future<int> clear() async {
    var freed = await fallback.clear();
    if (_dir.existsSync()) {
      await for (final e in _dir.list(followLinks: false)) {
        if (e is File && !_loadingPaths.contains(e.path)) {
          try {
            final len = await e.length();
            await e.delete();
            freed += len;
          } catch (_) {}
        }
      }
    }
    final debugDir = _debugOggDir;
    if (debugDir.existsSync() && !p.equals(debugDir.path, _dir.path)) {
      await for (final e in debugDir.list(followLinks: false)) {
        if (e is File) {
          try {
            final len = await e.length();
            await e.delete();
            freed += len;
          } catch (_) {}
        }
      }
    }
    return freed;
  }

  Future<void> trimCache() async {
    await fallback.trimCache();
    if (!_dir.existsSync()) return;
    final files = <File>[];
    var total = 0;
    await for (final e in _dir.list(followLinks: false)) {
      if (e is File && !_loadingPaths.contains(e.path)) {
        files.add(e);
        total += await e.length();
      }
    }
    if (total <= _maxCacheBytes) return;
    files.sort((a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()));
    for (final f in files) {
      if (total <= _maxCacheBytes) break;
      final len = await f.length();
      try {
        await f.delete();
        total -= len;
      } catch (_) {}
    }
  }

  /// Returns as soon as the audio can start. On cache miss, PlayPlay fetches
  /// the unauthenticated Spotify headfile in parallel with key extraction and
  /// streams the decrypted tail while playing.
  @override
  Future<LoadedAudio> open(
    String trackIdOrUri, {
    void Function(double progress)? progress,
  }) => _route(
    trackIdOrUri,
    () => fallback.open(trackIdOrUri, progress: progress),
    progress,
    streaming: true,
  );

  @override
  Future<LoadedAudio> load(
    String trackIdOrUri, {
    void Function(double progress)? progress,
  }) => _route(
    trackIdOrUri,
    () => fallback.load(trackIdOrUri, progress: progress),
    progress,
    streaming: false,
  );

  Future<LoadedAudio> _route(
    String trackIdOrUri,
    Future<LoadedAudio> Function() viaFallback,
    void Function(double progress)? progress, {
    required bool streaming,
  }) async {
    if (!_desktopApiEnabled || kIsWeb) return viaFallback();
    final isEpisode =
        trackIdOrUri.startsWith('spotify:episode:') ||
        trackIdOrUri.contains('/episode/');
    if (!_isPrimaryDesktopSession &&
        !desktopAuth.hasDesktopCredentials &&
        !await desktopAuth.tryImportLocalDbrts()) {
      return viaFallback();
    }

    final trackId = SpotifyId.fromUri(trackIdOrUri).toBase62();
    if (isEpisode) {
      // External RSS episodes stream on-demand via HttpRangeAudio in
      // [fallback] without buffering a whole hour-long show in memory.
      // Only fall through to PlayPlay v5 (EPISODE_V4) for Spotify-hosted DRM
      // episodes that would otherwise require a Web/Widevine session.
      try {
        return await viaFallback();
      } on TrackPlaybackException catch (e) {
        if (e.kind != TrackPlaybackFailure.webSignInRequired &&
            e.kind != TrackPlaybackFailure.unavailable) {
          rethrow;
        }
      }
      return _inFlight.putIfAbsent('episode:$trackId', () async {
        try {
          return await _loadPlayPlayTrack(
            trackId,
            progress,
            streaming: streaming,
            isEpisode: true,
          );
        } finally {
          unawaited(_inFlight.remove('episode:$trackId'));
        }
      });
    }

    try {
      final loaded = await _inFlight.putIfAbsent(trackId, () async {
        try {
          return await _loadPlayPlayTrack(
            trackId,
            progress,
            streaming: streaming,
          );
        } finally {
          unawaited(_inFlight.remove(trackId));
        }
      });
      if (!streaming && loaded.stream != null) {
        await loaded.stream!.done;
      }
      return loaded;
    } catch (e) {
      if (_isPrimaryDesktopSession) {
        debugPrint('[playplay-src] PlayPlay v5 failed for $trackId ($e)');
        if (e is TrackPlaybackException) rethrow;
        final msg = e.toString();
        final unavailable =
            msg.contains('No Ogg Vorbis file') ||
            msg.contains('no audio file') ||
            msg.contains('HTTP 404');
        throw TrackPlaybackException(
          unavailable
              ? TrackPlaybackFailure.unavailable
              : TrackPlaybackFailure.network,
          unavailable ? '此曲目暂不可通过 Desktop API 播放' : '播放加载失败，请稍后重试',
          e,
        );
      }
      debugPrint(
        '[playplay-src] PlayPlay v5 failed for $trackId ($e), falling back to EME',
      );
      return viaFallback();
    }
  }

  bool get _isPrimaryDesktopSession => authService?.isDesktopSession == true;

  bool get _desktopApiEnabled =>
      _isPrimaryDesktopSession || (useDesktopApi?.call() ?? false);

  Future<String> _ensureAccessToken({bool forceRefresh = false}) {
    if (_isPrimaryDesktopSession) {
      return forceRefresh
          ? authService!.refreshAccessToken()
          : authService!.ensureAccessToken();
    }
    return desktopAuth.ensureDesktopAccessToken(forceRefresh: forceRefresh);
  }

  Future<String> _ensureClientToken() {
    if (_isPrimaryDesktopSession) {
      return authService!.ensureClientToken();
    }
    return desktopAuth.ensureDesktopClientToken();
  }

  /// Whether Desktop API (PlayPlay) playback and direct Ogg downloads are
  /// currently enabled.
  bool get isDesktopApiEnabled => _desktopApiEnabled;

  /// Downloads and decrypts the full `.ogg` file for [trackIdOrUri] using
  /// Spotify Desktop API (PlayPlay v5 + pure-Rust AES-128-CTR).
  ///
  /// Throws [StateError] if Desktop API playback is disabled or if the item
  /// is not a music track.
  Future<File> downloadTrackOgg(
    String trackIdOrUri, {
    void Function(double progress)? onProgress,
  }) async {
    if (kIsWeb || !_desktopApiEnabled) {
      throw StateError('Desktop API playback is required to download tracks');
    }
    if (trackIdOrUri.contains(':episode:') ||
        trackIdOrUri.contains('/episode/')) {
      throw StateError('Episodes are not supported for Ogg download');
    }
    final trackId = SpotifyId.fromUri(trackIdOrUri).toBase62();
    final loaded = await _loadPlayPlayTrack(
      trackId,
      onProgress,
      streaming: false,
    );
    if (loaded.stream != null) {
      await loaded.stream!.done;
    }
    final file = loaded.file;
    if (!file.existsSync()) {
      throw StateError('Decrypted Ogg file was not produced for $trackId');
    }
    return file;
  }

  /// [fallback] keeps a prefetched song ready to be opened without asking
  /// Spotify again, which a plain [load] would not.
  @override
  Future<void> prefetch(String trackIdOrUri) async {
    if (!_desktopApiEnabled) return fallback.prefetch(trackIdOrUri);
    try {
      await load(trackIdOrUri);
    } catch (_) {}
  }

  @override
  void warmUp(String trackIdOrUri) {
    if (!_desktopApiEnabled) {
      fallback.warmUp(trackIdOrUri);
      return;
    }
    if (kIsWeb ||
        trackIdOrUri.contains(':episode:') ||
        trackIdOrUri.contains('/episode/')) {
      return;
    }
    unawaited(open(trackIdOrUri).catchError((Object _) => _unusedWarmup()));
  }

  static LoadedAudio _unusedWarmup() => throw StateError('warmup ignored');

  Future<LoadedAudio> _loadPlayPlayTrack(
    String trackId,
    void Function(double progress)? progress, {
    required bool streaming,
    bool isEpisode = false,
  }) async {
    progress?.call(0.05);
    var accessToken = await _ensureAccessToken();
    final clientToken = await _ensureClientToken();

    // 1. Resolve Ogg Vorbis 20B file_id via extended-metadata (1-time 401
    // force-refresh retry without touching the Web session).
    String fileIdHex;
    try {
      fileIdHex = await _resolveOggFileId(
        trackId,
        accessToken: accessToken,
        clientToken: clientToken,
        isEpisode: isEpisode,
      );
    } on _DesktopAuthUnauthorized {
      accessToken = await _ensureAccessToken(forceRefresh: true);
      fileIdHex = await _resolveOggFileId(
        trackId,
        accessToken: accessToken,
        clientToken: clientToken,
        isEpisode: isEpisode,
      );
    }
    progress?.call(0.15);

    final targetFile = _cacheFile(fileIdHex);
    if (_isValidCachedOgg(targetFile)) {
      if (debugSaveOgg?.call() == true) {
        unawaited(_exportDebugOggFromFile(trackId, fileIdHex, targetFile));
      }
      progress?.call(1.0);
      return _buildLoadedAudio(trackId, fileIdHex, targetFile);
    } else if (targetFile.existsSync()) {
      // Remove any previously corrupted cache file (e.g. missing OggS magic).
      try {
        await targetFile.delete();
      } catch (_) {}
    }

    // 2. Parallel fast-start:
    //    (a) PlayPlay v5 key exchange + pure-Rust key extraction
    //    (b) Unauthenticated headfile fetch (heads-fa-tls13.spotifycdn.com)
    //    (c) storage-resolve/v2 CDN URLs (all mirrors kept for failover)
    Future<Uint8List> fetchKey() async {
      try {
        return PlayPlayNativeFfi.extractAudioKey(
          await _exchangePlayPlayKey(
            fileIdHex,
            accessToken: accessToken,
            clientToken: clientToken,
            isEpisode: isEpisode,
          ),
        );
      } on _DesktopAuthUnauthorized {
        accessToken = await _ensureAccessToken(forceRefresh: true);
        return PlayPlayNativeFfi.extractAudioKey(
          await _exchangePlayPlayKey(
            fileIdHex,
            accessToken: accessToken,
            clientToken: clientToken,
            isEpisode: isEpisode,
          ),
        );
      }
    }

    Future<List<String>> fetchCdnUrls() async {
      try {
        return await _resolveCdnUrls(
          fileIdHex,
          accessToken: accessToken,
          clientToken: clientToken,
        );
      } on _DesktopAuthUnauthorized {
        accessToken = await _ensureAccessToken(forceRefresh: true);
        return _resolveCdnUrls(
          fileIdHex,
          accessToken: accessToken,
          clientToken: clientToken,
        );
      }
    }

    final keyFuture = fetchKey();
    final headFuture = streaming
        ? _fetchHeadFileUnauthenticated(fileIdHex)
        : Future<Uint8List?>.value(null);
    final cdnUrlsFuture = fetchCdnUrls();

    final results = await Future.wait<Object?>([
      keyFuture,
      headFuture,
      cdnUrlsFuture,
    ]);
    final audioKey = results[0]! as Uint8List;
    final headEncrypted = results[1] as Uint8List?;
    final cdnUrls = results[2]! as List<String>;
    progress?.call(0.35);

    if (streaming) {
      final streamed = await _openProgressiveStream(
        trackId: trackId,
        fileIdHex: fileIdHex,
        targetFile: targetFile,
        audioKey: audioKey,
        headEncrypted: headEncrypted,
        cdnUrls: cdnUrls,
        progress: progress,
      );
      if (streamed != null) return streamed;
    }

    // Full download path (used by [load] or if CDN omitted Content-Length).
    http.Response? resp;
    Object? lastErr;
    for (final url in cdnUrls) {
      try {
        final candidate = await _client.get(
          Uri.parse(url),
          headers: {'User-Agent': PlayPlayDesktopAuthService.desktopUserAgent},
        );
        if (candidate.statusCode == 200) {
          resp = candidate;
          break;
        }
        lastErr = TrackPlaybackException(
          TrackPlaybackFailure.network,
          'CDN 下载失败: HTTP ${candidate.statusCode}',
        );
      } catch (e) {
        lastErr = e;
      }
    }
    if (resp == null) {
      if (lastErr is TrackPlaybackException) throw lastErr;
      throw TrackPlaybackException(
        TrackPlaybackFailure.network,
        'CDN 下载失败: $lastErr',
        lastErr,
      );
    }
    progress?.call(0.85);

    final dec = await PlayPlayNativeFfi.decryptRange(
      audioKey,
      0,
      resp.bodyBytes,
    );
    final oggBytes = _stripSpotifyHeader(dec);
    await _persistOgg(targetFile, oggBytes);
    if (debugSaveOgg?.call() == true) {
      unawaited(_exportDebugOggBytes(trackId, fileIdHex, oggBytes));
    }

    progress?.call(1.0);
    unawaited(trimCache());
    debugPrint(
      '[playplay-src] Ready $trackId -> ${p.basename(targetFile.path)} (${oggBytes.length} bytes)',
    );
    return _buildLoadedAudio(trackId, fileIdHex, targetFile);
  }

  /// Fetches the unauthenticated Spotify headfile (~128 KB leading encrypted
  /// Ogg) so playback can start immediately without waiting for the full song.
  /// Returns null on 404 or network error so playback falls back seamlessly to
  /// streaming from the CDN URL at offset 0.
  Future<Uint8List?> _fetchHeadFileUnauthenticated(String fileIdHex) async {
    for (final host in _headFileHosts) {
      try {
        final resp = await _client
            .get(
              Uri.parse('$host$fileIdHex'),
              headers: {
                'User-Agent': PlayPlayDesktopAuthService.desktopUserAgent,
              },
            )
            .timeout(const Duration(seconds: 4));
        if (resp.statusCode == 200 &&
            resp.bodyBytes.length > _spotifyOggHeaderSize + 64) {
          debugPrint(
            '[playplay-src] Headfile hit ($host): ${resp.bodyBytes.length} bytes',
          );
          return resp.bodyBytes;
        }
      } catch (_) {
        // Try next headfile host or fall back to CDN stream from byte 0.
      }
    }
    return null;
  }

  Future<LoadedAudio?> _openProgressiveStream({
    required String trackId,
    required String fileIdHex,
    required File targetFile,
    required Uint8List audioKey,
    required Uint8List? headEncrypted,
    required List<String> cdnUrls,
    void Function(double progress)? progress,
  }) async {
    Uint8List initialPlain = Uint8List(0);
    var headerStrip = 0;
    var nextEncOffset = 0;

    if (headEncrypted != null && headEncrypted.length > _spotifyOggHeaderSize) {
      // Spotify's unauthenticated headfile CDN (`heads-fa-tls13.spotifycdn.com`)
      // serves plaintext Ogg (0xA7 Spotify header + plaintext Vorbis pages).
      // Only decrypt if the head bytes are not already plaintext OggS.
      final bool alreadyPlain =
          _hasOggMagicAt(headEncrypted, 0) ||
          _hasOggMagicAt(headEncrypted, _spotifyOggHeaderSize);
      final decHead = alreadyPlain
          ? headEncrypted
          : await PlayPlayNativeFfi.decryptRange(audioKey, 0, headEncrypted);
      final stripped = _stripSpotifyHeader(decHead);
      headerStrip = decHead.length - stripped.length;
      initialPlain = stripped;
      nextEncOffset = headEncrypted.length;
    }

    http.StreamedResponse? tailResp;
    var openedUrl = cdnUrls.first;
    Object? lastOpenErr;
    for (final candidateUrl in cdnUrls) {
      try {
        final req = http.Request('GET', Uri.parse(candidateUrl))
          ..headers['User-Agent'] = PlayPlayDesktopAuthService.desktopUserAgent;
        if (nextEncOffset > 0) {
          req.headers['Range'] = 'bytes=$nextEncOffset-';
        }
        final resp = await _client
            .send(req)
            .timeout(const Duration(seconds: 15));
        if (resp.statusCode == 200 || resp.statusCode == 206) {
          tailResp = resp;
          openedUrl = candidateUrl;
          break;
        }
        await resp.stream.listen(null).cancel();
        lastOpenErr = TrackPlaybackException(
          TrackPlaybackFailure.network,
          'CDN 下载失败: HTTP ${resp.statusCode}',
        );
      } catch (e) {
        lastOpenErr = e;
      }
    }
    if (tailResp == null) {
      if (lastOpenErr is TrackPlaybackException) throw lastOpenErr;
      throw TrackPlaybackException(
        TrackPlaybackFailure.network,
        'CDN 下载失败: $lastOpenErr',
        lastOpenErr,
      );
    }

    int? totalEncrypted;
    if (tailResp.statusCode == 206) {
      final range = tailResp.headers['content-range'];
      final totalStr = range?.split('/').last;
      totalEncrypted = int.tryParse(totalStr ?? '');
    } else {
      totalEncrypted = tailResp.contentLength;
      if (nextEncOffset > 0) {
        // CDN ignored Range and is sending from offset 0.
        nextEncOffset = 0;
      }
    }
    if (totalEncrypted == null || totalEncrypted <= _spotifyOggHeaderSize) {
      await tailResp.stream.listen(null).cancel();
      return null;
    }
    // Without a headfile, assume the standard 0xA7 Spotify Ogg header strip.
    if (initialPlain.isEmpty) {
      headerStrip = _spotifyOggHeaderSize;
    }

    final progressive = PlayPlayProgressiveAudio.start(
      client: _client,
      audioKey: audioKey,
      totalEncryptedLength: totalEncrypted,
      headerStrip: headerStrip,
      initialPlaintext: initialPlain,
      nextEncryptedOffset: nextEncOffset,
      cdnUrl: openedUrl,
      cdnUrls: cdnUrls,
      openTailResponse: tailResp,
      onProgress: progress,
      onComplete: (fullOgg) async {
        await _persistOgg(targetFile, fullOgg);
        if (debugSaveOgg?.call() == true) {
          await _exportDebugOggBytes(trackId, fileIdHex, fullOgg);
        }
        unawaited(trimCache());
      },
    );

    debugPrint(
      '[playplay-src] Fast-start $trackId (head=${initialPlain.length}B, total=${progressive.length}B)',
    );
    return _buildLoadedAudio(
      trackId,
      fileIdHex,
      targetFile,
      stream: progressive,
      onRelease: progressive.cancel,
    );
  }

  static bool _hasOggMagicAt(Uint8List bytes, int offset) =>
      bytes.length >= offset + 4 &&
      bytes[offset] == 0x4F &&
      bytes[offset + 1] == 0x67 &&
      bytes[offset + 2] == 0x67 &&
      bytes[offset + 3] == 0x53;

  static bool _isValidCachedOgg(File file) {
    if (!file.existsSync()) return false;
    try {
      if (file.lengthSync() <= 1024) return false;
      final raf = file.openSync();
      try {
        final header = raf.readSync(4);
        return _hasOggMagicAt(header, 0);
      } finally {
        raf.closeSync();
      }
    } catch (_) {
      return false;
    }
  }

  static Uint8List _stripSpotifyHeader(Uint8List dec) =>
      _hasOggMagicAt(dec, _spotifyOggHeaderSize)
      ? Uint8List.sublistView(dec, _spotifyOggHeaderSize)
      : dec;

  Directory get _debugOggDir =>
      debugOggDirectoryProvider?.call() ??
      Directory('$_rootDir${Platform.pathSeparator}debug_ogg');

  Future<void> _exportDebugOggBytes(
    String trackId,
    String fileIdHex,
    Uint8List oggBytes,
  ) async {
    try {
      final dir = _debugOggDir;
      await dir.create(recursive: true);
      final out = File(
        '${dir.path}${Platform.pathSeparator}${trackId}_$fileIdHex.ogg',
      );
      final tmp = File('${out.path}.part');
      await tmp.writeAsBytes(oggBytes, flush: true);
      if (out.existsSync()) await out.delete();
      await tmp.rename(out.path);
      debugPrint(
        '[playplay-src] Debug OGG saved -> ${out.path} (${oggBytes.length} bytes)',
      );
    } catch (e) {
      debugPrint('[playplay-src] Debug OGG save skipped: $e');
    }
  }

  Future<void> _exportDebugOggFromFile(
    String trackId,
    String fileIdHex,
    File source,
  ) async {
    try {
      final dir = _debugOggDir;
      await dir.create(recursive: true);
      final out = File(
        '${dir.path}${Platform.pathSeparator}${trackId}_$fileIdHex.ogg',
      );
      if (out.existsSync() && out.lengthSync() == source.lengthSync()) return;
      await source.copy(out.path);
      debugPrint('[playplay-src] Debug OGG copied -> ${out.path}');
    } catch (e) {
      debugPrint('[playplay-src] Debug OGG copy skipped: $e');
    }
  }

  Future<void> _persistOgg(File targetFile, Uint8List oggBytes) async {
    _loadingPaths.add(targetFile.path);
    try {
      await _cacheLock.run(() async {
        await _dir.create(recursive: true);
        final tmp = File('${targetFile.path}.part');
        await tmp.writeAsBytes(oggBytes, flush: true);
        if (targetFile.existsSync()) await targetFile.delete();
        await tmp.rename(targetFile.path);
      });
    } finally {
      _loadingPaths.remove(targetFile.path);
    }
  }

  LoadedAudio _buildLoadedAudio(
    String trackId,
    String fileIdHex,
    File file, {
    PlayPlayProgressiveAudio? stream,
    void Function()? onRelease,
  }) {
    final fileIdBytes = Uint8List.fromList([
      for (var i = 0; i < fileIdHex.length; i += 2)
        int.parse(fileIdHex.substring(i, i + 2), radix: 16),
    ]);
    return LoadedAudio(
      playbackInfo: const AudioPlaybackInfo(
        bitrate: 160000,
        format: 'OGG_VORBIS_160',
      ),
      file: file,
      source: TrackAudioFile(
        fileId: fileIdBytes,
        format: AudioFileFormat.oggVorbis160,
      ),
      durationMs: null,
      trackId: trackId,
      stream: stream,
      emeContent: null,
      onRelease: onRelease,
    );
  }

  Future<String> _resolveOggFileId(
    String trackId, {
    required String accessToken,
    required String clientToken,
    bool isEpisode = false,
  }) async {
    final body = isEpisode
        ? _pbBytes(
            2,
            _concat([
              _pbBytes(1, utf8.encode('spotify:episode:$trackId')),
              _pbBytes(2, _pbVarint(1, 12)), // EPISODE_V4
              _pbBytes(2, _pbVarint(1, 52)), // AUDIO_FILES
            ]),
          )
        : (PlayPlayNativeFfi.tryBuildExtendedMetadataReq(trackId) ??
              _pbBytes(
                2,
                _concat([
                  _pbBytes(1, utf8.encode('spotify:track:$trackId')),
                  _pbBytes(2, _pbVarint(1, 10)), // TRACK_V4
                  _pbBytes(2, _pbVarint(1, 52)), // AUDIO_FILES
                ]),
              ));
    final resp = await _client.post(
      Uri.parse('$_spclientHost/extended-metadata/v0/extended-metadata'),
      headers: {
        'Authorization': 'Bearer $accessToken',
        'client-token': clientToken,
        'Content-Type': 'application/x-protobuf',
        'Accept': 'application/x-protobuf',
        'User-Agent': PlayPlayDesktopAuthService.desktopUserAgent,
      },
      body: body,
    );
    if (resp.statusCode == 401) {
      throw const _DesktopAuthUnauthorized();
    }
    if (resp.statusCode != 200) {
      throw StateError('extended-metadata HTTP ${resp.statusCode}');
    }
    final rustFid = PlayPlayNativeFfi.tryParseOggFileId(resp.bodyBytes);
    if (rustFid != null && rustFid.length == 40) return rustFid;
    final files = <int, String>{};
    void scan(Uint8List buf, int depth) {
      if (depth > 6) return;
      final flds = _parseFields(buf);
      Uint8List? f1;
      int? f2;
      for (final (fn, wt, numVal, bytesVal) in flds) {
        if (fn == 1 && wt == 2 && bytesVal != null && bytesVal.length == 20) {
          f1 = bytesVal;
        } else if (fn == 2 && wt == 0 && numVal != null) {
          f2 = numVal;
        }
      }
      if (f1 != null && f2 != null && flds.length <= 3) {
        final hex = _toHex(f1);
        if (!hex.startsWith('ab67616d')) {
          files[f2] = hex;
          return;
        }
      }
      for (final (_, wt, _, bytesVal) in flds) {
        if (wt == 2 && bytesVal != null && bytesVal.length >= 22) {
          try {
            scan(bytesVal, depth + 1);
          } catch (_) {}
        }
      }
    }

    scan(resp.bodyBytes, 0);
    for (final fmt in const [1, 2, 0]) {
      if (files.containsKey(fmt)) return files[fmt]!;
    }
    throw StateError('No OGG Vorbis AudioFile found for $trackId');
  }

  Future<Uint8List> _exchangePlayPlayKey(
    String fileIdHex, {
    required String accessToken,
    required String clientToken,
    bool isEpisode = false,
  }) async {
    final reqPb = isEpisode
        ? _concat([
            _pbVarint(1, 5), // PLAYPLAY_VERSION = 5
            _pbBytes(2, _playPlayToken),
            _pbVarint(4, 1), // INTERACTIVE
            _pbVarint(5, 2), // AUDIO_EPISODE
            _pbVarint(6, DateTime.now().millisecondsSinceEpoch ~/ 1000),
          ])
        : (PlayPlayNativeFfi.tryBuildKeyReq() ??
              _concat([
                _pbVarint(1, 5), // PLAYPLAY_VERSION = 5
                _pbBytes(2, _playPlayToken),
                _pbVarint(4, 1), // INTERACTIVE
                _pbVarint(5, 1), // AUDIO_TRACK
                _pbVarint(6, DateTime.now().millisecondsSinceEpoch ~/ 1000),
              ]));
    final resp = await _client.post(
      Uri.parse('$_spclientHost/playplay/v1/key/$fileIdHex'),
      headers: {
        'Authorization': 'Bearer $accessToken',
        'client-token': clientToken,
        'Content-Type': 'application/x-protobuf',
        'Accept': 'application/x-protobuf',
        'User-Agent': 'Spotify/1.3.1.234 Win32_x86_64/0',
      },
      body: reqPb,
    );
    if (resp.statusCode == 401) {
      throw const _DesktopAuthUnauthorized();
    }
    if (resp.statusCode != 200) {
      throw StateError('PlayPlay HTTP ${resp.statusCode}');
    }
    final rustKey = PlayPlayNativeFfi.tryParseKeyResp(resp.bodyBytes);
    if (rustKey != null && rustKey.length == 16) return rustKey;
    for (final (fn, wt, _, bytesVal) in _parseFields(resp.bodyBytes)) {
      if (fn == 1 && wt == 2 && bytesVal != null && bytesVal.length == 16) {
        return bytesVal;
      }
    }
    throw StateError('playplay-invalid-key');
  }

  Future<List<String>> _resolveCdnUrls(
    String fileIdHex, {
    required String accessToken,
    required String clientToken,
  }) async {
    final url =
        '$_spclientHost/storage-resolve/v2/files/audio/interactive/11/$fileIdHex'
        '?version=10000000&product=9&platform=39&alt=json';
    final resp = await _client.get(
      Uri.parse(url),
      headers: {
        'Authorization': 'Bearer $accessToken',
        'client-token': clientToken,
        'Accept': 'application/json',
        'User-Agent': PlayPlayDesktopAuthService.desktopUserAgent,
      },
    );
    if (resp.statusCode == 401) {
      throw const _DesktopAuthUnauthorized();
    }
    if (resp.statusCode != 200) {
      throw StateError('storage-resolve HTTP ${resp.statusCode}');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final urls = (data['cdnurl'] as List<dynamic>?)
        ?.whereType<String>()
        .where((u) => u.isNotEmpty)
        .toList();
    if (urls == null || urls.isEmpty) {
      throw StateError('storage-resolve returned no cdnurl');
    }
    return urls;
  }

  // Minimal Protobuf helpers
  static String _toHex(Uint8List b) =>
      b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

  static Uint8List _encodeVarint(int value) {
    final out = <int>[];
    var v = value;
    while (true) {
      final b = v & 0x7F;
      v >>>= 7;
      if (v != 0) {
        out.add(b | 0x80);
      } else {
        out.add(b);
        break;
      }
    }
    return Uint8List.fromList(out);
  }

  static Uint8List _pbVarint(int fn, int v) => v == 0
      ? Uint8List(0)
      : _concat([_encodeVarint((fn << 3) | 0), _encodeVarint(v)]);

  static Uint8List _pbBytes(int fn, List<int> b) => b.isEmpty
      ? Uint8List(0)
      : _concat([
          _encodeVarint((fn << 3) | 2),
          _encodeVarint(b.length),
          Uint8List.fromList(b),
        ]);

  static Uint8List _concat(List<Uint8List> parts) {
    final total = parts.fold<int>(0, (s, p) => s + p.length);
    final out = Uint8List(total);
    var off = 0;
    for (final p in parts) {
      out.setAll(off, p);
      off += p.length;
    }
    return out;
  }

  static List<(int, int, int?, Uint8List?)> _parseFields(Uint8List buf) {
    final out = <(int, int, int?, Uint8List?)>[];
    var pos = 0;
    int readVarint() {
      var res = 0;
      var shift = 0;
      while (pos < buf.length) {
        final b = buf[pos++];
        res |= (b & 0x7F) << shift;
        if ((b & 0x80) == 0) return res;
        shift += 7;
      }
      throw const FormatException('Truncated varint');
    }

    while (pos < buf.length) {
      final tag = readVarint();
      final fn = tag >> 3;
      final wt = tag & 7;
      if (wt == 0) {
        out.add((fn, wt, readVarint(), null));
      } else if (wt == 2) {
        final len = readVarint();
        out.add((fn, wt, null, Uint8List.sublistView(buf, pos, pos + len)));
        pos += len;
      } else if (wt == 1) {
        pos += 8;
      } else if (wt == 5) {
        pos += 4;
      } else {
        break;
      }
    }
    return out;
  }
}

class _DesktopAuthUnauthorized implements Exception {
  const _DesktopAuthUnauthorized();
}
