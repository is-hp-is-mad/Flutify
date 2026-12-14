import 'dart:typed_data';

import '../auth/proto_codec.dart';

/// Protobuf encoding/decoding for `collection/v2/paging` and
/// `collection/v2/write` (no code generation).
///
/// The underlying protocol of the desktop library's "collection" sets (field
/// numbers match the desktop xpui protobufjs definitions):
/// ```
/// PageRequest  { 1 username; 2 set; 3 pagination_token; 4 limit }
/// PageResponse { 1 items(repeated CollectionItem); 2 next_page_token; 3 sync_token }
/// WriteRequest { 1 username; 2 set; 3 items(repeated CollectionItem); 4 client_update_id }
/// CollectionItem { 1 identifier(URI); 2 added_at(seconds); 3 is_removed }
/// ```
/// Values of `set`: `collection` (tracks + albums), `artist` (followed
/// artists).
/// All parsing is lenient: missing / unknown fields never throw.
class CollectionCodec {
  CollectionCodec._();

  /// Name of the set holding tracks + albums.
  static const String setCollection = 'collection';

  /// Name of the set holding followed artists.
  static const String setArtist = 'artist';

  /// MIME type of requests / responses.
  static const String contentType =
      'application/vnd.collection-v2.spotify.proto';

  /// Builds a page request. An empty [token] means the first page.
  static Uint8List encodePageRequest({
    required String username,
    required String set,
    String token = '',
    int limit = 300,
  }) {
    return (ProtoWriter()
          ..string(1, username)
          ..string(2, set)
          ..string(3, token)
          ..int32(4, limit))
        .toBytes();
  }

  /// Builds a write request: [added] true adds to the set, false removes
  /// (is_removed).
  static Uint8List encodeWriteRequest({
    required String username,
    required String set,
    required String uri,
    required bool added,
    required DateTime now,
    required String clientUpdateId,
  }) {
    final item = ProtoWriter()
      ..string(1, uri)
      ..int32(2, now.millisecondsSinceEpoch ~/ 1000)
      ..boolValue(3, !added);
    return (ProtoWriter()
          ..string(1, username)
          ..string(2, set)
          ..message(3, item)
          ..string(4, clientUpdateId))
        .toBytes();
  }

  /// Parses a page response.
  static CollectionPage decodePage(Uint8List data) {
    final items = <CollectionEntry>[];
    var next = '';
    try {
      ProtoReader(data).forEach((f) {
        if (f.number == 1 && f.wireType == 2) {
          final entry = _decodeItem(f.bytesValue);
          if (entry != null) items.add(entry);
        }
        if (f.number == 2 && f.wireType == 2) next = f.asString;
      });
    } catch (_) {
      // Truncated response: keep the entries parsed so far
    }
    return CollectionPage(items: items, nextToken: next);
  }

  static CollectionEntry? _decodeItem(Uint8List bytes) {
    var uri = '';
    var addedAt = 0;
    var removed = false;
    try {
      ProtoReader(bytes).forEach((f) {
        if (f.number == 1 && f.wireType == 2) uri = f.asString;
        if (f.number == 2 && f.wireType == 0) addedAt = f.varintValue;
        if (f.number == 3 && f.wireType == 0) removed = f.varintValue != 0;
      });
    } catch (_) {}
    if (uri.isEmpty || removed) return null;
    return CollectionEntry(uri: uri, addedAt: addedAt);
  }
}

/// An entry in a set (is_removed entries already filtered out).
class CollectionEntry {
  /// Entity URI, e.g. `spotify:track:xxx` (kept as is when the prefix is
  /// missing).
  final String uri;

  /// Time added (epoch seconds; 0 when missing).
  final int addedAt;

  const CollectionEntry({required this.uri, required this.addedAt});

  /// The URI's entity type: `track` / `album` / `artist` …; empty string if
  /// unrecognized.
  String get kind {
    final parts = uri.split(':');
    return parts.length >= 3 && parts.first == 'spotify' ? parts[1] : '';
  }

  /// The last segment of the URI (base62 id).
  String get id => uri.substring(uri.lastIndexOf(':') + 1);
}

/// One page of set entries.
class CollectionPage {
  final List<CollectionEntry> items;

  /// Cursor for the next page; an empty string means this is the last page.
  final String nextToken;

  const CollectionPage({required this.items, required this.nextToken});
}
