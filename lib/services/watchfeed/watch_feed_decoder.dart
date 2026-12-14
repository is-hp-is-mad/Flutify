import 'dart:convert';
import 'dart:typed_data';

import '../../core/rust_core.dart';
import '../../models/watch_feed.dart';
import '../../src/rust/api/watchfeed.dart' as rust;
import '../rust_backend_bridge.dart';
import 'watch_feed_service.dart';

/// Watch Feed response -> in-memory model.
///
/// In production everything is parsed by Rust (the watchfeed_backend in
/// `flutify_core`), see [RustWatchFeedDecoder]; this interface only serves as
/// a test seam: the Rust core is not loaded in unit tests, so a stand-in can
/// be injected.
abstract interface class WatchFeedDecoder {
  /// `watch-feed-view/v1/feed` Protobuf response.
  Future<WatchFeedPage> feed(Uint8List bytes);

  /// `browsita/v1/browse` Protobuf response -> the first WatchFeed section;
  /// null if there is none.
  Future<WatchFeedShelf?> browseShelf(Uint8List bytes);

  /// `discovery-from-seed` Protobuf response -> card row; null when there is
  /// no content.
  Future<WatchFeedShelf?> seedShelf(Uint8List bytes);

  /// `data` of the Pathfinder `watchFeedEntity` response.
  Future<WatchFeedEntityPage> entityFeed(Map<String, dynamic> data);

  /// `data` of the Pathfinder `watchFeedView` response; [previousItems] is
  /// written into the next-page token.
  Future<WatchFeedPage> discoveryFeedView(
    Map<String, dynamic> data, {
    List<String> previousItems = const [],
  });
}

/// Production implementation: delegates parsing to Rust.
class RustWatchFeedDecoder implements WatchFeedDecoder {
  const RustWatchFeedDecoder();

  void _ensureReady() {
    if (!RustCore.ready) {
      throw const WatchFeedException('Rust 核心未加载，无法解析 Watch Feed');
    }
  }

  @override
  Future<WatchFeedPage> feed(Uint8List bytes) async {
    _ensureReady();
    return RustBackendBridge.watchFeedPageFromDto(
      await rust.rustParseWatchFeed(bytes: bytes),
    );
  }

  @override
  Future<WatchFeedShelf?> browseShelf(Uint8List bytes) async {
    _ensureReady();
    final dto = await rust.rustParseWatchFeedBrowseShelf(bytes: bytes);
    return dto == null ? null : RustBackendBridge.watchFeedShelfFromDto(dto);
  }

  @override
  Future<WatchFeedShelf?> seedShelf(Uint8List bytes) async {
    _ensureReady();
    final dto = await rust.rustParseWatchFeedSeedShelf(bytes: bytes);
    return dto == null ? null : RustBackendBridge.watchFeedShelfFromDto(dto);
  }

  @override
  Future<WatchFeedEntityPage> entityFeed(Map<String, dynamic> data) async {
    _ensureReady();
    return RustBackendBridge.watchFeedEntityPageFromDto(
      await rust.rustParseWatchFeedEntity(dataJson: jsonEncode(data)),
    );
  }

  @override
  Future<WatchFeedPage> discoveryFeedView(
    Map<String, dynamic> data, {
    List<String> previousItems = const [],
  }) async {
    _ensureReady();
    return RustBackendBridge.watchFeedPageFromDto(
      await rust.rustParseWatchFeedDiscoveryView(
        dataJson: jsonEncode(data),
        previousItems: previousItems,
      ),
    );
  }
}
