import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../lyrics/zh_script.dart';

/// Artist imagery from the Apple Music catalog for the artist with the same
/// name as the Spotify artist: a square photo and an optional motion video.
class AppleMusicArtistMedia {
  /// mzstatic image template (with `{w}x{h}{c}.{f}` placeholders).
  final String artworkTemplate;

  /// Header background color from the Apple Music API (6 or 8 hex digits,
  /// e.g. `"6b6968"`).
  final String? bgColor;

  /// HLS master playlist of `editorialVideo`; empty when there is no motion
  /// video. Download it with [AppleMusicArtistService.video].
  final String? videoUrl;

  /// Video aspect ratio (1.0 for square, 16:9 for widescreen).
  final double videoAspectRatio;

  const AppleMusicArtistMedia({
    required this.artworkTemplate,
    this.bgColor,
    this.videoUrl,
    this.videoAspectRatio = 1,
  });

  /// URL of the photo center-cropped to [width]x[height] pixels.
  String artworkUrl(int width, int height) => artworkTemplate
      .replaceAll('{w}', '$width')
      .replaceAll('{h}', '$height')
      .replaceAll('{c}', 'cc')
      .replaceAll('{f}', 'jpg');
}

/// Apple Music artist header images (fetched the same way as the artist page
/// in Apple Music for Android 7.0):
///
/// - Uses the public developer token embedded in the music.apple.com web
///   player to access the `amp-api.music.apple.com` catalog API; no Apple
///   account is needed.
/// - Searches artists by name and only accepts a result whose normalized
///   name exactly matches the Spotify artist name; better to show nothing
///   than the wrong person.
/// - The video comes from `editorialVideo`: `motionArtistSquare1x1` for
///   narrow screens, `motionArtistWide16x9` for wide screens, falling back to
///   `motionArtistSingular16x9` when missing (same as the app). The master
///   playlist is unencrypted HLS and each bitrate variant is a single fMP4
///   file, downloaded directly and looped in a `<video>`.
///
/// Every failure returns null: this is decorative content and must not
/// affect the rest of the artist page.
class AppleMusicArtistService {
  final http.Client client;

  /// Disabled in tests (no real requests); see
  /// [SpotifyApiService.appleMusicArtist].
  final bool enabled;

  AppleMusicArtistService(this.client, {this.enabled = true});

  static const _origin = 'https://music.apple.com';
  static const _api = 'https://amp-api.music.apple.com';
  static const _timeout = Duration(seconds: 12);

  /// Video size cap: the lowest square video variant is about 2.5MB; this
  /// leaves plenty of headroom without accidentally downloading a whole
  /// high-bitrate stream.
  static const _videoLimit = 8 * 1024 * 1024;

  /// Target side length for the square narrow-screen video; widescreen picks
  /// the 16:9 variant whose height does not exceed this.
  static const _squareTarget = 768;
  static const _wideTargetHeight = 576;

  String? _token;
  DateTime _tokenExpiry = DateTime.fromMillisecondsSinceEpoch(0);
  Future<String?>? _pendingToken;

  final Map<String, ({DateTime until, AppleMusicArtistMedia? media})> _cache =
      {};
  final Map<String, Future<AppleMusicArtistMedia?>> _pending = {};
  final Map<String, ({DateTime until, Uint8List? bytes})> _videoCache = {};
  final Map<String, Future<Uint8List?>> _pendingVideo = {};

  /// [name] is the Spotify artist name (localized to the UI language);
  /// [language] is [AppLocale.spotifyLanguage].
  Future<AppleMusicArtistMedia?> find(
    String name, {
    required String language,
    required bool wide,
  }) {
    final trimmed = name.trim();
    if (!enabled || trimmed.isEmpty) return Future.value(null);
    final key = '$language|$wide|${normalize(trimmed)}';
    final cached = _cache[key];
    if (cached != null && cached.until.isAfter(DateTime.now())) {
      return Future.value(cached.media);
    }
    return _pending.putIfAbsent(key, () async {
      AppleMusicArtistMedia? media;
      var failed = false;
      try {
        media = await _load(trimmed, language, wide);
      } catch (_) {
        failed = true;
      } finally {
        unawaited(_pending.remove(key));
      }
      if (_cache.length >= 24) _cache.remove(_cache.keys.first);
      _cache[key] = (
        until: DateTime.now().add(
          failed ? const Duration(minutes: 1) : const Duration(minutes: 30),
        ),
        media: media,
      );
      return media;
    });
  }

  Future<AppleMusicArtistMedia?> _load(
    String name,
    String language,
    bool wide,
  ) async {
    final token = await _ensureToken();
    if (token == null) throw StateError('No Apple Music token');
    final (storefront, locale) = storefrontFor(language);
    var artist = await _search(token, name, storefront, locale);
    // If the localized name does not match (e.g. `周杰伦` with an English UI),
    // try once more with the US English catalog.
    if (artist == null && storefront != 'us') {
      artist = await _search(token, name, 'us', 'en-US');
    }
    if (artist == null) return null;
    final attributes = artist['attributes'] as Map<String, dynamic>;
    final artwork = attributes['artwork'] as Map<String, dynamic>?;
    final template = artwork?['url'] as String? ?? '';
    if (template.isEmpty) return null;
    final editorialVideo =
        attributes['editorialVideo'] as Map<String, dynamic>?;
    final (videoUrl, ratio) = pickVideo(editorialVideo, wide: wide);
    final bgColor = pickBgColor(
      artwork: artwork,
      videos: editorialVideo,
      wide: wide,
    );
    return AppleMusicArtistMedia(
      artworkTemplate: template,
      bgColor: bgColor,
      videoUrl: videoUrl,
      videoAspectRatio: ratio,
    );
  }

  /// Downloads the motion video of [media] (a single H.264 fMP4); returns
  /// null when there is no video or it fails, in which case only the photo
  /// is shown. Only the last few are kept, to avoid using too much memory
  /// when switching back and forth between artists.
  Future<Uint8List?> video(AppleMusicArtistMedia media) {
    final url = media.videoUrl;
    if (!enabled || url == null) return Future.value(null);
    final cached = _videoCache[url];
    if (cached != null && cached.until.isAfter(DateTime.now())) {
      return Future.value(cached.bytes);
    }
    return _pendingVideo.putIfAbsent(url, () async {
      Uint8List? bytes;
      try {
        bytes = await _downloadVideo(url, media.videoAspectRatio);
      } catch (_) {
      } finally {
        unawaited(_pendingVideo.remove(url));
      }
      if (_videoCache.length >= 3) _videoCache.remove(_videoCache.keys.first);
      _videoCache[url] = (
        until: DateTime.now().add(Duration(minutes: bytes == null ? 1 : 30)),
        bytes: bytes,
      );
      return bytes;
    });
  }

  // ---------------------------------------------------------------------------
  // Token
  // ---------------------------------------------------------------------------

  Future<String?> _ensureToken() {
    final token = _token;
    if (token != null && DateTime.now().isBefore(_tokenExpiry)) {
      return Future.value(token);
    }
    return _pendingToken ??= _fetchToken().whenComplete(
      () => _pendingToken = null,
    );
  }

  /// The web player puts the developer token (an ES256 JWT,
  /// `iss: AMPWebPlay`) in its entry script.
  Future<String?> _fetchToken() async {
    final page = await _get(Uri.parse('$_origin/us/browse'));
    final script = RegExp(r'/assets/index[^"]*\.js').firstMatch(page)?.group(0);
    if (script == null) return null;
    final js = await _get(Uri.parse('$_origin$script'));
    final token = extractToken(js);
    if (token == null) return null;
    _token = token;
    _tokenExpiry =
        tokenExpiry(token)?.subtract(const Duration(hours: 1)) ??
        DateTime.now().add(const Duration(hours: 12));
    return token;
  }

  static final RegExp _jwt = RegExp(
    r'eyJ[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{20,}',
  );

  /// The first JWT in the script whose issuer is AMPWebPlay.
  static String? extractToken(String script) {
    for (final m in _jwt.allMatches(script)) {
      final payload = _payload(m.group(0)!);
      if (payload?['iss'] == 'AMPWebPlay') return m.group(0);
    }
    return null;
  }

  static DateTime? tokenExpiry(String token) {
    final exp = _payload(token)?['exp'];
    return exp is num
        ? DateTime.fromMillisecondsSinceEpoch(exp.toInt() * 1000)
        : null;
  }

  static Map<String, dynamic>? _payload(String token) {
    final parts = token.split('.');
    if (parts.length != 3) return null;
    try {
      final decoded = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Catalog
  // ---------------------------------------------------------------------------

  /// UI language -> (storefront, display language). Artist names come back
  /// in the display language and only match if they equal Spotify's
  /// localized name.
  static (String, String) storefrontFor(String language) => switch (language) {
    'zh-CN' => ('cn', 'zh-Hans-CN'),
    'zh-TW' => ('tw', 'zh-Hant-TW'),
    'ja' => ('jp', 'ja'),
    _ => ('us', 'en-US'),
  };

  Future<Map<String, dynamic>?> _search(
    String token,
    String name,
    String storefront,
    String locale,
  ) async {
    final uri = Uri.parse('$_api/v1/catalog/$storefront/search').replace(
      queryParameters: {
        'term': name,
        'types': 'artists',
        'limit': '5',
        'l': locale,
        'extend': 'editorialVideo',
        'platform': 'web',
      },
    );
    final body = await _get(
      uri,
      headers: {'Authorization': 'Bearer $token', 'Origin': _origin},
    );
    final data = jsonDecode(body);
    final items =
        (((data as Map?)?['results'] as Map?)?['artists'] as Map?)?['data'];
    if (items is! List) return null;
    return matchArtist(name, items.whereType<Map<String, dynamic>>());
  }

  /// The first artist whose normalized name matches exactly; artists with the
  /// same name that have a motion video win (same-name artists are often
  /// cover / tribute accounts).
  static Map<String, dynamic>? matchArtist(
    String name,
    Iterable<Map<String, dynamic>> artists,
  ) {
    final target = normalize(name);
    if (target.isEmpty) return null;
    Map<String, dynamic>? first;
    for (final artist in artists) {
      final attributes = artist['attributes'];
      if (attributes is! Map<String, dynamic>) continue;
      if (normalize(attributes['name'] as String? ?? '') != target) continue;
      final video = attributes['editorialVideo'];
      if (video is Map && video.isNotEmpty) return artist;
      first ??= artist;
    }
    return first;
  }

  static final RegExp _nonWord = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  /// Ignores case, whitespace and punctuation, and folds Traditional Chinese
  /// into Simplified (`周杰倫` = `周杰伦`, `G.E.M.` = `GEM`).
  static String normalize(String name) {
    final lower = name.toLowerCase().replaceAll(_nonWord, '');
    return ZhScript.countTraditional(lower) > 0
        ? ZhScript.convert(lower, toSimplified: true)
        : lower;
  }

  /// Returns (master playlist URL, aspect ratio); the URL is null when no
  /// usable video exists.
  static (String?, double) pickVideo(
    Map<String, dynamic>? videos, {
    required bool wide,
  }) {
    if (videos == null) return (null, 1);
    final preferred = wide ? 'motionArtistWide16x9' : 'motionArtistSquare1x1';
    for (final (flavor, ratio) in [
      (preferred, wide ? 16 / 9 : 1.0),
      ('motionArtistSingular16x9', 16 / 9),
    ]) {
      final url = (videos[flavor] as Map?)?['video'];
      if (url is String && Uri.tryParse(url)?.scheme == 'https') {
        return (url, ratio);
      }
    }
    return (null, 1);
  }

  static final RegExp _hexColor = RegExp(
    r'^#?[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$',
  );

  /// Gets the header `bgColor` (same as Apple Music for Android 7.0's
  /// `profiles2.b.s`): with a motion video, prefer the matching variant's
  /// `previewFrame.bgColor`, otherwise fall back to `artwork.bgColor`.
  static String? pickBgColor({
    Map<String, dynamic>? artwork,
    Map<String, dynamic>? videos,
    required bool wide,
  }) {
    String? clean(Object? raw) {
      if (raw is! String) return null;
      final trimmed = raw.trim();
      if (!_hexColor.hasMatch(trimmed)) return null;
      return trimmed.startsWith('#') ? trimmed.substring(1) : trimmed;
    }

    if (videos != null) {
      final preferred = wide ? 'motionArtistWide16x9' : 'motionArtistSquare1x1';
      for (final flavor in [preferred, 'motionArtistSingular16x9']) {
        final entry = videos[flavor] as Map?;
        final videoUrl = entry?['video'];
        if (videoUrl is String && Uri.tryParse(videoUrl)?.scheme == 'https') {
          final previewBg = clean((entry?['previewFrame'] as Map?)?['bgColor']);
          if (previewBg != null) return previewBg;
          break;
        }
      }
    }
    return clean(artwork?['bgColor']);
  }

  // ---------------------------------------------------------------------------
  // Video
  // ---------------------------------------------------------------------------

  Future<Uint8List> _downloadVideo(String masterUrl, double ratio) async {
    final master = Uri.parse(masterUrl);
    final variant = pickVariant(await _get(master), wide: ratio > 1.2);
    if (variant == null) throw StateError('No AVC variant');
    final media = await _get(master.resolve(variant));
    final file = mediaFile(media);
    if (file == null) throw StateError('Unsupported media playlist');
    return _getBytes(master.resolve(variant).resolve(file));
  }

  static final RegExp _streamInf = RegExp(r'^#EXT-X-STREAM-INF:(.*)$');

  /// The highest H.264 (avc1), SDR variant in the master playlist whose
  /// resolution does not exceed the target; the lowest variant if none fits.
  static String? pickVariant(String master, {required bool wide}) {
    final lines = const LineSplitter().convert(master);
    String? best, smallest;
    var bestScore = -1, smallestScore = 1 << 30;
    for (var i = 0; i < lines.length - 1; i++) {
      final m = _streamInf.firstMatch(lines[i]);
      if (m == null) continue;
      final attrs = m.group(1)!;
      final uri = lines[i + 1].trim();
      if (uri.isEmpty || uri.startsWith('#')) continue;
      if (!attrs.contains('avc1') || attrs.contains('VIDEO-RANGE=PQ')) {
        continue;
      }
      final res = RegExp(r'RESOLUTION=(\d+)x(\d+)').firstMatch(attrs);
      final bandwidth =
          int.tryParse(
            RegExp(r'(?:^|,)BANDWIDTH=(\d+)').firstMatch(attrs)?.group(1) ?? '',
          ) ??
          0;
      if (res == null) continue;
      final h = int.parse(res.group(2)!);
      final limit = wide ? _wideTargetHeight : _squareTarget;
      // At the same resolution, pick the higher bitrate variant.
      final score = h * 100000000 + bandwidth;
      if (h <= limit && score > bestScore) {
        bestScore = score;
        best = uri;
      }
      if (score < smallestScore) {
        smallestScore = score;
        smallest = uri;
      }
    }
    return best ?? smallest;
  }

  /// The media file in a variant playlist: returned when every segment and
  /// the init segment point to the same fMP4, otherwise null.
  static String? mediaFile(String playlist) {
    final files = <String>{};
    for (final raw in const LineSplitter().convert(playlist)) {
      final line = raw.trim();
      if (line.startsWith('#EXT-X-MAP:')) {
        final uri = RegExp(r'URI="([^"]+)"').firstMatch(line)?.group(1);
        if (uri != null) files.add(uri);
      } else if (line.isNotEmpty && !line.startsWith('#')) {
        files.add(line);
      } else if (line.startsWith('#EXT-X-KEY:') && !line.contains('NONE')) {
        return null; // Encrypted segments can't be played directly.
      }
    }
    return files.length == 1 ? files.single : null;
  }

  // ---------------------------------------------------------------------------
  // HTTP
  // ---------------------------------------------------------------------------

  Future<String> _get(Uri uri, {Map<String, String>? headers}) async {
    final response = await client.get(uri, headers: headers).timeout(_timeout);
    if (response.statusCode != 200) {
      throw StateError('Apple Music HTTP ${response.statusCode}');
    }
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  }

  Future<Uint8List> _getBytes(Uri uri) async {
    final response = await client
        .send(http.Request('GET', uri))
        .timeout(_timeout);
    if (response.statusCode != 200) {
      await response.stream.listen(null).cancel();
      throw StateError('Apple Music video HTTP ${response.statusCode}');
    }
    if ((response.contentLength ?? 0) > _videoLimit) {
      await response.stream.listen(null).cancel();
      throw StateError('Apple Music video exceeds size limit');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(_timeout)) {
      if (bytes.length + chunk.length > _videoLimit) {
        throw StateError('Apple Music video exceeds size limit');
      }
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  }
}
