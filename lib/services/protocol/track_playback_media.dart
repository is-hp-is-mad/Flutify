import 'dart:convert';

import 'package:http/http.dart' as http;
import '../../core/rust_core.dart';
import '../../src/rust/api/backend.dart' as rust;
import '../network/http2_client.dart';
import '../rust_backend_bridge.dart';

/// A file_id is a hex string (whole bytes).
final RegExp _hexId = RegExp(r'^(?:[0-9a-fA-F]{2})+$');

/// One audio file returned by `track-playback/v1/media` (file_id + format +
/// bitrate).
class PlaybackFile {
  final String fileIdHex;
  final int format;
  final int bitrate;

  /// The manifest group this entry came from (`file_ids_mp4` /
  /// `file_ids_mp4_cbcs`). macOS FairPlay only accepts the encryption form of
  /// the cbcs group (schm=cbcs).
  final String formatKey;

  /// Audio records in the cbcs group may carry an `encoding_id` (FairPlay's
  /// assetId).
  final String? encodingId;

  const PlaybackFile({
    required this.fileIdHex,
    required this.format,
    required this.bitrate,
    this.formatKey = '',
    this.encodingId,
  });
}

/// Track playback media info (name / duration / available MP4 file list).
class TrackPlaybackMedia {
  final String name;
  final int durationMs;
  final List<PlaybackFile> mp4Files;
  final List<String> externalUrls;

  const TrackPlaybackMedia({
    required this.name,
    required this.durationMs,
    required this.mp4Files,
    this.externalUrls = const [],
  });

  /// Whether there are MP4 files (doesn't mean every DRM backend supports their
  /// encryption format).
  bool get hasMp4 => mp4Files.isNotEmpty;

  /// The Widevine path only picks the lowest bitrate in the CENC group.
  /// CBCS must never go to a native backend that only supports CENC, even if
  /// its bitrate is lower or it's listed first.
  PlaybackFile? selectForFree() {
    final sorted = mp4Files.where((f) => f.formatKey == 'file_ids_mp4').toList()
      ..sort((a, b) => a.bitrate.compareTo(b.bitrate));
    return sorted.isEmpty ? null : sorted.first;
  }

  /// Picks the cbcs file for FairPlay: only from the `file_ids_mp4_cbcs` group,
  /// lowest bitrate; returns null when there are no cbcs entries (the track
  /// can't be decrypted on macOS, and the caller reports it as unavailable).
  /// Matches the Spotify web player: with the FairPlay keySystem it only asks
  /// the manifest for file_ids_mp4_cbcs (see the vendor player's FILE_IDS_CBCS
  /// branch).
  PlaybackFile? selectCbcsForFairPlay() {
    final cbcs = mp4Files
        .where((f) => f.formatKey == 'file_ids_mp4_cbcs')
        .toList();
    if (cbcs.isEmpty) return null;
    cbcs.sort((a, b) => a.bitrate.compareTo(b.bitrate));
    return cbcs.first;
  }
}

/// Lenient int conversion (the server sometimes sends format/bitrate as
/// strings).
int _toInt(dynamic v) {
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? 0;
  return 0;
}

/// Extracts the playable item. When the egress region doesn't match the
/// track's original ID, Spotify puts the same song under a different
/// `spotify:track:` key, and the original ID doesn't appear in `media`.
Map<String, dynamic>? _mediaItem(Object? media, String uri) {
  if (media is! Map) return null;
  Map<String, dynamic>? itemOf(Object? entry) {
    if (entry is! Map) return null;
    final item = entry['item'];
    if (item is Map<String, dynamic>) return item;
    if (item is Map) return Map<String, dynamic>.from(item);
    return null;
  }

  final direct = itemOf(media[uri]);
  if (direct != null) return direct;
  for (final entry in media.values) {
    final item = itemOf(entry);
    if (item != null) return item;
  }
  return null;
}

/// Fetches `track-playback/v1/media` (desktop identity) for the CENC MP4 file
/// list.
///
/// This is the file list source for the Widevine/EME path (different from the
/// OGG/MP3 list in metadata.proto).
Future<TrackPlaybackMedia> fetchTrackPlaybackMedia(
  String trackIdOrUri, {
  required Future<Map<String, String>> Function() headers,
  http.Client? client,
}) async {
  if (client == null && RustCore.ready) {
    final proxy = await RustBackendBridge.proxyForUrl(
      'https://spclient.wg.spotify.com/track-playback/v1/media',
    );
    if (proxy != null) {
      try {
        final dto = await rust.rustFetchTrackPlaybackMedia(
          spclientBase: 'https://spclient.wg.spotify.com',
          trackIdOrUri: trackIdOrUri,
          proxy: proxy,
        );
        return _mediaFromDto(dto);
      } catch (_) {}
    }
  }
  final c = client ?? appHttpClient();
  try {
    final id = trackIdOrUri.split(':').last.split('?').first.split('/').last;
    final isEpisode =
        trackIdOrUri.startsWith('spotify:episode:') ||
        trackIdOrUri.contains('/episode/');
    final uri = 'spotify:${isEpisode ? 'episode' : 'track'}:$id';
    final url = Uri.parse(
      'https://spclient.wg.spotify.com/track-playback/v1/media/$uri'
      '?manifestFileFormat=file_ids_mp4&manifestFileFormat=file_ids_mp4_cbcs'
      '${isEpisode ? '&manifestFileFormat=file_urls_external&manifestFileFormat=file_urls_mp3' : ''}',
    );
    final h = await headers();
    final res = await c.get(url, headers: {...h, 'Accept': 'application/json'});
    if (res.statusCode != 200) {
      throw StateError('track-playback 失败：HTTP ${res.statusCode}');
    }
    if (RustCore.ready) {
      try {
        final dto = rust.rustParseTrackPlaybackMediaJson(
          body: res.bodyBytes,
          trackIdOrUri: uri,
        );
        return _mediaFromDto(dto);
      } catch (_) {}
    }
    final body = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final item = _mediaItem(body['media'], uri);
    if (item == null) throw StateError('track-playback 响应缺 item');
    final metadata = item['metadata'] as Map<String, dynamic>? ?? {};
    final manifest = item['manifest'] as Map<String, dynamic>? ?? {};

    final files = <PlaybackFile>[];
    final externalUrls = <String>[];
    for (final entry in manifest.entries) {
      if (entry.key == 'file_urls_external' || entry.key == 'file_urls_mp3') {
        for (final file in entry.value as List? ?? []) {
          final url = file is Map ? file['file_url'] : null;
          final parsed = url is String ? Uri.tryParse(url) : null;
          if (parsed?.scheme == 'https' && parsed!.host.isNotEmpty) {
            externalUrls.add(url as String);
          }
        }
      }
      if (!entry.key.startsWith('file_ids_mp4')) continue;
      for (final f in (entry.value as List? ?? [])) {
        final m = f as Map<String, dynamic>;
        // A file_id that is not a hex string can't be used as an id (it also
        // names the cache file): skip this entry rather than failing the
        // whole track
        final fid = m['file_id'];
        if (fid is! String || !_hexId.hasMatch(fid)) continue;
        files.add(
          PlaybackFile(
            fileIdHex: fid,
            format: _toInt(m['format']),
            bitrate: _toInt(m['bitrate']),
            formatKey: entry.key,
            encodingId: m['encoding_id']?.toString(),
          ),
        );
      }
    }
    return TrackPlaybackMedia(
      name: metadata['name'] as String? ?? '',
      durationMs: _toInt(metadata['duration']),
      mp4Files: files,
      externalUrls: externalUrls,
    );
  } finally {
    if (client == null) c.close();
  }
}

/// Fetches the sneaktables policy=1 HLS manifest (with EXT-X-KEY PSSH +
/// EXT-X-MAP/BYTERANGE).
///
/// This manifest is the source of the EME initData (PSSH) and the structure
/// HLS.js uses to feed segments.
Future<String> fetchHlsManifest(
  String fileIdHex, {
  required Future<Map<String, String>> Function() headers,
  http.Client? client,
}) async {
  if (client == null && RustCore.ready) {
    final proxy = await RustBackendBridge.proxyForUrl(
      'https://spclient.wg.spotify.com/sneaktables/v2/hls/1/$fileIdHex/audio.m3u8',
    );
    if (proxy != null) {
      try {
        return await rust.rustFetchHlsManifest(
          spclientBase: 'https://spclient.wg.spotify.com',
          fileIdHex: fileIdHex,
          proxy: proxy,
        );
      } catch (_) {}
    }
  }
  final c = client ?? appHttpClient();
  try {
    final url = Uri.parse(
      'https://spclient.wg.spotify.com/sneaktables/v2/hls/1/$fileIdHex/audio.m3u8',
    );
    final h = await headers();
    final res = await c.get(
      url,
      headers: {...h, 'Accept': 'application/vnd.apple.mpegurl'},
    );
    if (res.statusCode != 200) {
      throw StateError('sneaktables HLS 清单失败：HTTP ${res.statusCode}');
    }
    return res.body;
  } finally {
    if (client == null) c.close();
  }
}

TrackPlaybackMedia _mediaFromDto(rust.RustTrackPlaybackMediaDto dto) =>
    TrackPlaybackMedia(
      name: dto.name,
      durationMs: dto.durationMs,
      mp4Files: [
        for (final f in dto.mp4Files)
          PlaybackFile(
            fileIdHex: f.fileIdHex,
            format: f.format,
            bitrate: f.bitrate,
            formatKey: f.formatKey,
            encodingId: f.encodingId,
          ),
      ],
      externalUrls: dto.externalUrls,
    );
