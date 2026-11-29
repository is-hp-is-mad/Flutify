import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/rust_core.dart';
import '../../models/lyrics.dart';
import '../../models/lyrics_query.dart';
import '../../src/rust/api/backend.dart' as rust;
import '../auth/auth_constants.dart';
import '../network/retry_after_cooldown.dart';
import '../rust_backend_bridge.dart';
import 'community_lyrics.dart';
import 'lyrics_disk_cache.dart';
import 'rich_lyrics_mapper.dart';

/// 从开源 `AMLL TTML DB` 按 Spotify 曲目 ID 直查精校逐字 TTML 富歌词：
/// 默认经 AMLL 作者在仓库 README 中提供的镜像 `https://amll-ttml-db.stevexmh.net/spotify/{trackId}` 拉取
///（`raw.githubusercontent.com` 在中国大陆常被阻断；jsDelivr 因仓库超过 50 MB 返回 403），
/// 默认镜像网络失败时退回 GitHub 原始仓库；支持在设置中配置自定义镜像前缀或 `{trackId}` 模板地址。
///
/// - 命中结果按 `'amll|v1|{trackId}'` 写入本地 [LyricsDiskCache]；
/// - HTTP 404 记入会话级内存负缓存（按镜像前缀 + trackId 分桶），避免重复请求缺失曲目；
/// - 超时 / 5xx / 429 / 断网 / 超体积上限一律不写负缓存，返回 `networkError: true` 以便后续重试。
class AmllTtmlLyricsSource implements OriginalLyricsSource {
  static const String defaultBaseUrl =
      'https://amll-ttml-db.stevexmh.net/spotify/{trackId}';
  static const String githubBaseUrl =
      'https://raw.githubusercontent.com/amll-dev/amll-ttml-db/main';
  static const Duration timeout = Duration(seconds: 5);
  static const int maxResponseBytes = 2 * 1024 * 1024;
  static const int maxNegativeCacheEntries = 512;

  static final RegExp _safeTrackId = RegExp(r'^[A-Za-z0-9_-]+$');

  final http.Client _client;
  final LyricsDiskCache? cache;
  final Duration requestTimeout;
  final bool useRustBackend;
  final RetryAfterCooldown _rateLimit;
  final SpotifyLyrics? Function(String xml)? parser;
  String Function() _mirrorUrl;

  /// 会话级 404 负缓存（有序去重，满额淘汰最旧条目，防止长会话内存膨胀）。
  final LinkedHashSet<String> _notFound = LinkedHashSet<String>();

  AmllTtmlLyricsSource(
    this._client, {
    this.cache,
    String Function()? mirrorUrl,
    this.requestTimeout = timeout,
    this.useRustBackend = false,
    DateTime Function()? now,
    this.parser,
  }) : _mirrorUrl = mirrorUrl ?? (() => ''),
       _rateLimit = RetryAfterCooldown(now: now);

  LyricsProvider get provider => LyricsProvider.amllTtml;

  /// 运行期绑定偏好读取器（例如在 `FlutifyApp` 里接入 `prefs.amllMirrorUrl`）。
  set mirrorUrlProvider(String Function() provider) => _mirrorUrl = provider;

  /// 当前生效的 AMLL 基础前缀（用于计算智能歌词缓存配置签名）。
  String get effectiveMirrorUrl => effectiveBaseUrl(_mirrorUrl());

  static String cacheKey(LyricsQuery query) => 'amll|v1|${query.trackId.trim()}';

  /// 校验用户输入的 AMLL 镜像地址：空串表示恢复默认源，非空须为合法 http(s) 地址。
  static bool isValidMirrorUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return true;
    final probe = trimmed.replaceAll('{trackId}', 'track');
    final uri = Uri.tryParse(probe);
    return uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty;
  }

  /// 规范化基础前缀；自定义地址无效时安全回退到默认镜像。
  static String effectiveBaseUrl(String rawMirrorUrl) {
    final trimmed = rawMirrorUrl.trim();
    if (trimmed.isEmpty || !isValidMirrorUrl(trimmed)) {
      return defaultBaseUrl;
    }
    return trimmed.replaceFirst(RegExp(r'/+$'), '');
  }

  /// 为指定 Spotify [trackId] 构造安全的 TTML 请求 URL；非法 trackId 返回 null。
  static Uri? buildTrackUri(String trackId, {String mirrorUrl = ''}) {
    final id = trackId.trim();
    if (id.isEmpty || !_safeTrackId.hasMatch(id)) return null;
    final base = effectiveBaseUrl(mirrorUrl);
    final encodedId = Uri.encodeComponent(id);
    final raw = base.contains('{trackId}')
        ? base.replaceAll('{trackId}', encodedId)
        : '$base/spotify-lyrics/$encodedId.ttml';
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty) {
      return null;
    }
    return uri;
  }

  /// 清除本会话内的 404 负缓存（清歌词缓存时调用）。
  void clearNegativeCache() => _notFound.clear();

  /// 删除单曲的磁盘缓存与会话负缓存（「重新获取歌词」）。
  Future<void> forget(LyricsQuery query) async {
    final id = query.trackId.trim();
    if (id.isNotEmpty) {
      _notFound.removeWhere((entry) => entry.endsWith('|$id'));
    }
    await cache?.remove(cacheKey(query));
  }

  @override
  Future<SourceLyricsLookup> findLyrics(LyricsQuery query) async {
    final id = query.trackId.trim();
    final url = buildTrackUri(id, mirrorUrl: _mirrorUrl());
    if (url == null) return const SourceLyricsLookup(null);

    final key = cacheKey(query);
    final generation = cache?.generation;
    final cachedXml = await cache?.read(key);
    if (cachedXml != null) {
      final parsed = _parseXml(cachedXml);
      if (parsed != null && parsed.isSynced) {
        return SourceLyricsLookup(parsed);
      }
    }

    final negKey = '${effectiveBaseUrl(_mirrorUrl())}|$id';
    if (_notFound.contains(negKey)) {
      return const SourceLyricsLookup(null);
    }

    var fetched = await _fetchXml(url);
    if (fetched.networkError &&
        effectiveBaseUrl(_mirrorUrl()) == defaultBaseUrl) {
      fetched = await _fetchXml(buildTrackUri(id, mirrorUrl: githubBaseUrl)!);
    }
    if (fetched.notFound) {
      _rememberNotFound(negKey);
      return const SourceLyricsLookup(null);
    }
    if (fetched.networkError || fetched.xml == null) {
      return SourceLyricsLookup(null, networkError: fetched.networkError);
    }

    final parsed = _parseXml(fetched.xml!);
    if (parsed == null || !parsed.isSynced) {
      return const SourceLyricsLookup(null);
    }
    await cache?.write(key, fetched.xml!, expectedGeneration: generation);
    return SourceLyricsLookup(parsed);
  }

  SpotifyLyrics? _parseXml(String xml) {
    final custom = parser;
    if (custom != null) {
      try {
        return custom(xml);
      } catch (_) {
        return null;
      }
    }
    return RichLyricsMapper.parseTtml(xml, provider: provider);
  }

  void _rememberNotFound(String negKey) {
    _notFound.remove(negKey);
    _notFound.add(negKey);
    while (_notFound.length > maxNegativeCacheEntries) {
      _notFound.remove(_notFound.first);
    }
  }

  Future<({String? xml, bool notFound, bool networkError})> _fetchXml(
    Uri url,
  ) async {
    if (_rateLimit.active) {
      return (xml: null, notFound: false, networkError: true);
    }

    final headers = <String, String>{
      'User-Agent': SpotifyAuthConstants.webUserAgent,
      'Accept': 'application/ttml+xml, application/xml, text/xml, text/plain',
    };

    if (useRustBackend && RustCore.ready) {
      try {
        final proxy = await RustBackendBridge.proxyForUrl(url.toString());
        if (proxy != null) {
          final raw = await rust
              .rustLyricsHttpRequest(
                method: 'GET',
                url: url.toString(),
                headers: [for (final e in headers.entries) (e.key, e.value)],
                body: null,
                proxy: proxy,
              )
              .timeout(requestTimeout);
          final probeRes = http.Response.bytes(const [], raw.status);
          if (_rateLimit.observe(probeRes)) {
            return (xml: null, notFound: false, networkError: true);
          }
          if (raw.status == 404) {
            return (xml: null, notFound: true, networkError: false);
          }
          if (raw.status == 403 || raw.status >= 500 || raw.status == 0) {
            return (xml: null, notFound: false, networkError: true);
          }
          if (raw.status != 200) {
            return (xml: null, notFound: false, networkError: false);
          }
          if (raw.body.length > maxResponseBytes) {
            return (xml: null, notFound: false, networkError: true);
          }
          return (
            xml: utf8.decode(raw.body, allowMalformed: false),
            notFound: false,
            networkError: false,
          );
        }
      } catch (_) {
        return (xml: null, notFound: false, networkError: true);
      }
    }

    final abort = Completer<void>();
    try {
      return await (() async {
        final req = http.AbortableRequest('GET', url, abortTrigger: abort.future)
          ..headers.addAll(headers);
        final res = await _client.send(req);
        if (_rateLimit.observe(
          http.Response.bytes(const [], res.statusCode, headers: res.headers),
        )) {
          return (xml: null, notFound: false, networkError: true);
        }
        if (res.statusCode == 404) {
          return (xml: null, notFound: true, networkError: false);
        }
        if (res.statusCode == 403 ||
            res.statusCode >= 500 ||
            res.statusCode == 0) {
          return (xml: null, notFound: false, networkError: true);
        }
        if (res.statusCode != 200) {
          return (xml: null, notFound: false, networkError: false);
        }
        final bytes = <int>[];
        await for (final chunk in res.stream) {
          if (bytes.length + chunk.length > maxResponseBytes) {
            return (xml: null, notFound: false, networkError: true);
          }
          bytes.addAll(chunk);
        }
        return (
          xml: utf8.decode(bytes, allowMalformed: false),
          notFound: false,
          networkError: false,
        );
      })().timeout(requestTimeout);
    } catch (_) {
      return (xml: null, notFound: false, networkError: true);
    } finally {
      if (!abort.isCompleted) abort.complete();
    }
  }
}
