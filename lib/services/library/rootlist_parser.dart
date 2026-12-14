import '../../models/playlist.dart';
import '../pathfinder/pathfinder_parsers.dart';
import 'playlist_cover.dart';

/// Parses the spclient `playlist/v2/user/{username}/rootlist` (JSON) into a
/// list of playlists.
///
/// Response structure (missing fields are always handled leniently):
/// ```
/// contents.items[]     { uri, attributes.timestamp }          // matches metaItems by index
/// contents.metaItems[] { attributes{name,pictureSize[] | picture}, length, ownerUsername }
/// ```
/// - Only `spotify:playlist:*` entries are playlists; `spotify:start-group:`
///   / `end-group:` are folder markers, and playlists inside folders are
///   flattened in order of appearance (the app has no folder hierarchy yet);
/// - "Liked Songs" isn't in the rootlist; it comes separately from the
///   collection set.
class RootlistParser {
  RootlistParser._();

  static List<SpotifyPlaylist> parse(Map<String, dynamic> json) {
    final contents = _map(json['contents']);
    final items = _list(contents?['items']);
    final metas = _list(contents?['metaItems']);

    final result = <SpotifyPlaylist>[];
    for (var i = 0; i < items.length; i++) {
      final uri = _map(items[i])?['uri'];
      if (uri is! String || !uri.startsWith('spotify:playlist:')) continue;

      final meta = i < metas.length ? _map(metas[i]) : null;
      final attributes = _map(meta?['attributes']);
      final owner = meta?['ownerUsername'] as String? ?? '';

      result.add(
        SpotifyPlaylist(
          id: PathfinderParsers.idFromUri(uri),
          name: attributes?['name'] as String? ?? '',
          uri: uri,
          description: PathfinderParsers.stripHtml(
            attributes?['description'] as String? ?? '',
          ),
          ownerName: owner,
          // pictureSize / uploaded cover picture; when neither is present the
          // data source builds a 2×2 grid from the tracks
          images: PlaylistCover.fromAttributes(attributes),
          totalTracks: _int(meta?['length']) ?? 0,
        ),
      );
    }
    return result;
  }

  static Map<String, dynamic>? _map(Object? v) =>
      v is Map<String, dynamic> ? v : null;
  static List<Object?> _list(Object? v) => v is List ? v : const [];
  static int? _int(Object? v) =>
      v is num ? v.toInt() : (v is String ? int.tryParse(v) : null);
}
