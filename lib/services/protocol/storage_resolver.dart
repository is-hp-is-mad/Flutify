import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../core/constants/spotify_endpoints.dart';
import '../../core/rust_core.dart';
import '../../src/rust/api/backend.dart' as rust;
import '../auth/proto_codec.dart';
import '../network/http2_client.dart';
import '../rust_backend_bridge.dart';

/// `storage-resolve` response
/// (`spotify.download.proto.StorageResolveResponse`, proto3).
class StorageResolveResult {
  /// CDN = 0 (direct download); STORAGE = 1 (legacy chunked storage);
  /// RESTRICTED = 3 (no permission).
  final int result;
  final List<String> cdnUrls;
  final Uint8List fileId;

  const StorageResolveResult({
    required this.result,
    required this.cdnUrls,
    required this.fileId,
  });

  bool get isCdn => result == 0;

  factory StorageResolveResult.parse(Uint8List data) {
    var result = 0;
    final cdnUrls = <String>[];
    var fileId = Uint8List(0);
    ProtoReader(data).forEach((f) {
      if (f.number == 1 && f.wireType == 0) result = f.varintValue;
      if (f.number == 2 && f.wireType == 2) cdnUrls.add(f.asString);
      if (f.number == 4 && f.wireType == 2) fileId = f.bytesValue;
    });
    return StorageResolveResult(
      result: result,
      cdnUrls: cdnUrls,
      fileId: fileId,
    );
  }
}

/// Resolves CDN URLs for an audio file
/// (`GET /storage-resolve/files/audio/interactive/{fileIdHex}`).
///
/// Matches librespot `spclient.rs::get_audio_storage`; if that path returns
/// 404, falls back to the desktop client's
/// `storage-resolve/v2/files/audio/interactive/{fileIdHex}`.
Future<StorageResolveResult> resolveAudioStorage({
  required String fileIdHex,
  required Future<Map<String, String>> Function() headers,
  http.Client? client,
}) async {
  if (client == null && RustCore.ready) {
    final proxy = await RustBackendBridge.proxyForUrl(
      '${SpotifyEndpoints.defaultSpClientBase}/storage-resolve/files/audio/interactive/$fileIdHex',
    );
    if (proxy != null) {
      final dto = await rust.rustResolveAudioStorage(
        spclientBase: SpotifyEndpoints.defaultSpClientBase,
        fileIdHex: fileIdHex,
        proxy: proxy,
      );
      return StorageResolveResult(
        result: dto.result,
        cdnUrls: dto.cdnUrls,
        fileId: Uint8List.fromList(dto.fileId),
      );
    }
  }
  final c = client ?? appHttpClient();
  try {
    final paths = [
      '/storage-resolve/files/audio/interactive/$fileIdHex',
      '/storage-resolve/v2/files/audio/interactive/$fileIdHex',
    ];
    http.Response? last;
    for (final path in paths) {
      final res = await c.get(
        Uri.parse('https://spclient.wg.spotify.com$path'),
        headers: await headers(),
      );
      if (res.statusCode == 200) {
        final result = StorageResolveResult.parse(res.bodyBytes);
        if (result.cdnUrls.isEmpty) {
          throw StateError(
            'storage-resolve 未返回 CDN 地址（result=${result.result}）',
          );
        }
        return result;
      }
      last = res;
      if (res.statusCode != 404) break;
    }
    throw StateError('storage-resolve 失败：HTTP ${last?.statusCode}');
  } finally {
    if (client == null) c.close();
  }
}
