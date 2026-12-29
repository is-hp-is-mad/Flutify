import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../../core/utils/spotify_id.dart';
import '../../models/audio_playback_info.dart';
import '../auth/playplay_desktop_auth_service.dart';
import '../cache/cache_location.dart';
import '../network/http2_client.dart';
import '../playplay/playplay_native_ffi.dart';
import 'audio_cache_store.dart';
import 'eme_track_audio_source.dart';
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
  final EmeTrackAudioSource fallback;
  final bool Function()? useDesktopApi;
  final http.Client _client;
  final String cacheDirectory;
  final String Function()? cacheDirectoryProvider;
  final CacheLock _cacheLock;

  final Map<String, Future<LoadedAudio>> _inFlight = {};
  final Set<String> _loadingPaths = {};
  int _maxCacheBytes = 512 * 1024 * 1024;

  PlayPlayTrackAudioSource({
    required this.desktopAuth,
    required this.fallback,
    required this.cacheDirectory,
    this.useDesktopApi,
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

  /// Returns as soon as the audio can start. [fallback] keeps downloading
  /// behind it: waiting for the whole song there is what [load] is for.
  @override
  Future<LoadedAudio> open(
    String trackIdOrUri, {
    void Function(double progress)? progress,
  }) => _route(
    trackIdOrUri,
    () => fallback.open(trackIdOrUri, progress: progress),
    progress,
  );

  @override
  Future<LoadedAudio> load(
    String trackIdOrUri, {
    void Function(double progress)? progress,
  }) => _route(
    trackIdOrUri,
    () => fallback.load(trackIdOrUri, progress: progress),
    progress,
  );

  Future<LoadedAudio> _route(
    String trackIdOrUri,
    Future<LoadedAudio> Function() viaFallback,
    void Function(double progress)? progress,
  ) async {
    if (!_desktopApiEnabled || kIsWeb) return viaFallback();
    final isEpisode =
        trackIdOrUri.startsWith('spotify:episode:') ||
        trackIdOrUri.contains('/episode/');
    if (isEpisode) return viaFallback();
    if (!desktopAuth.hasDesktopCredentials &&
        !await desktopAuth.tryImportLocalDbrts()) {
      return viaFallback();
    }

    final trackId = SpotifyId.fromUri(trackIdOrUri).toBase62();
    try {
      return await _inFlight.putIfAbsent(trackId, () async {
        try {
          return await _loadPlayPlayTrack(trackId, progress);
        } finally {
          unawaited(_inFlight.remove(trackId));
        }
      });
    } catch (e) {
      debugPrint(
        '[playplay-src] PlayPlay v5 failed for $trackId ($e), falling back to EME',
      );
      return viaFallback();
    }
  }

  bool get _desktopApiEnabled => useDesktopApi?.call() ?? false;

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
    if (!_desktopApiEnabled) fallback.warmUp(trackIdOrUri);
  }

  Future<LoadedAudio> _loadPlayPlayTrack(
    String trackId,
    void Function(double progress)? progress,
  ) async {
    progress?.call(0.05);
    final accessToken = await desktopAuth.ensureDesktopAccessToken();
    final clientToken = await desktopAuth.ensureDesktopClientToken();

    // 1. Resolve Ogg Vorbis 20B file_id via extended-metadata
    final fileIdHex = await _resolveOggFileId(
      trackId,
      accessToken: accessToken,
      clientToken: clientToken,
    );
    progress?.call(0.15);

    final targetFile = _cacheFile(fileIdHex);
    if (targetFile.existsSync() && targetFile.lengthSync() > 1024) {
      progress?.call(1.0);
      return _buildLoadedAudio(trackId, fileIdHex, targetFile);
    }

    // 2. PlayPlay v5 key exchange -> 16B obfuscated_key -> 16B plaintext AES-128 K0
    final obfKey = await _exchangePlayPlayKey(
      fileIdHex,
      accessToken: accessToken,
      clientToken: clientToken,
    );
    progress?.call(0.25);
    final audioKey = await PlayPlayNativeFfi.extractAudioKey(obfKey);
    progress?.call(0.35);

    // 3. Resolve CDN URL & download encrypted Ogg
    final cdnUrl = await _resolveCdnUrl(
      fileIdHex,
      accessToken: accessToken,
      clientToken: clientToken,
    );
    final resp = await _client.get(
      Uri.parse(cdnUrl),
      headers: {'User-Agent': PlayPlayDesktopAuthService.desktopUserAgent},
    );
    if (resp.statusCode != 200) {
      throw TrackPlaybackException(
        TrackPlaybackFailure.network,
        'CDN 下载失败: HTTP ${resp.statusCode}',
      );
    }
    progress?.call(0.85);

    // 4. Pure-Rust hardware AES-128-CTR decrypt (~4 ms) + strip 0xA7 Spotify Ogg header
    final dec = await PlayPlayNativeFfi.decryptRange(
      audioKey,
      0,
      resp.bodyBytes,
    );
    final oggBytes =
        (dec.length > _spotifyOggHeaderSize &&
            dec[_spotifyOggHeaderSize] == 0x4F &&
            dec[_spotifyOggHeaderSize + 1] == 0x67 &&
            dec[_spotifyOggHeaderSize + 2] == 0x67 &&
            dec[_spotifyOggHeaderSize + 3] == 0x53)
        ? Uint8List.sublistView(dec, _spotifyOggHeaderSize)
        : dec;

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

    progress?.call(1.0);
    unawaited(trimCache());
    debugPrint(
      '[playplay-src] Ready $trackId -> ${p.basename(targetFile.path)} (${oggBytes.length} bytes)',
    );
    return _buildLoadedAudio(trackId, fileIdHex, targetFile);
  }

  LoadedAudio _buildLoadedAudio(String trackId, String fileIdHex, File file) {
    final fileIdBytes = Uint8List.fromList([
      for (var i = 0; i < fileIdHex.length; i += 2)
        int.parse(fileIdHex.substring(i, i + 2), radix: 16),
    ]);
    return LoadedAudio(
      playbackInfo: const AudioPlaybackInfo(
        bitrate: 160000,
        format: AudioFileFormat.oggVorbis160,
      ),
      file: file,
      source: TrackAudioFile(
        fileId: fileIdBytes,
        format: AudioFileFormat.oggVorbis160,
      ),
      durationMs: null,
      trackId: trackId,
      emeContent: null,
    );
  }

  Future<String> _resolveOggFileId(
    String trackId, {
    required String accessToken,
    required String clientToken,
  }) async {
    final uri = utf8.encode('spotify:track:$trackId');
    final ent = _concat([
      _pbBytes(1, uri),
      _pbBytes(2, _pbVarint(1, 10)), // TRACK_V4
      _pbBytes(2, _pbVarint(1, 52)), // AUDIO_FILES
    ]);
    final body = _pbBytes(2, ent);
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
    if (resp.statusCode != 200) {
      throw StateError('extended-metadata HTTP ${resp.statusCode}');
    }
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
  }) async {
    final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final reqPb = _concat([
      _pbVarint(1, 5), // PLAYPLAY_VERSION = 5
      _pbBytes(2, _playPlayToken),
      _pbVarint(4, 1), // INTERACTIVE
      _pbVarint(5, 1), // AUDIO_TRACK
      _pbVarint(6, ts),
    ]);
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
    if (resp.statusCode != 200) {
      throw StateError('PlayPlay HTTP ${resp.statusCode}');
    }
    for (final (fn, wt, _, bytesVal) in _parseFields(resp.bodyBytes)) {
      if (fn == 1 && wt == 2 && bytesVal != null && bytesVal.length == 16) {
        return bytesVal;
      }
    }
    throw StateError('playplay-invalid-key');
  }

  Future<String> _resolveCdnUrl(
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
    if (resp.statusCode != 200) {
      throw StateError('storage-resolve HTTP ${resp.statusCode}');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final urls = data['cdnurl'] as List<dynamic>?;
    if (urls == null || urls.isEmpty) {
      throw StateError('storage-resolve returned no cdnurl');
    }
    return urls.first as String;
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
