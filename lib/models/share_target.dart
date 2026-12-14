import '../core/rust_core.dart';
import '../core/utils/spotify_id.dart';
import '../src/rust/api/protocol.dart' as rust;
import 'album.dart';
import 'artist.dart';
import 'playlist.dart';
import 'track.dart';

/// Shareable Spotify content types; [path] is used for the web link, URI and
/// embed URL alike.
enum ShareKind {
  track('track'),
  album('album'),
  playlist('playlist'),
  artist('artist');

  final String path;

  const ShareKind(this.path);
}

/// Embedded player size: matches the two heights of Spotify's official embed
/// generator.
enum EmbedSize {
  standard(352),
  compact(152);

  final int height;

  const EmbedSize(this.height);
}

/// The target of one share: title, subtitle and cover are shown in the share
/// sheet; the link and embed code are derived from the id.
class ShareTarget {
  final ShareKind kind;
  final String id;
  final String title;
  final String subtitle;
  final String imageUrl;

  const ShareTarget({
    required this.kind,
    required this.id,
    required this.title,
    this.subtitle = '',
    this.imageUrl = '',
  });

  factory ShareTarget.track(SpotifyTrack track) => ShareTarget(
    kind: ShareKind.track,
    id: track.id,
    title: track.name,
    subtitle: track.artistNames,
    imageUrl: track.coverUrl,
  );

  factory ShareTarget.album(SpotifyAlbum album) => ShareTarget(
    kind: ShareKind.album,
    id: album.id,
    title: album.name,
    subtitle: album.artistNames,
    imageUrl: album.coverUrl,
  );

  factory ShareTarget.playlist(SpotifyPlaylist playlist) => ShareTarget(
    kind: ShareKind.playlist,
    id: playlist.id,
    title: playlist.name,
    subtitle: playlist.ownerName,
    imageUrl: playlist.coverUrl,
  );

  factory ShareTarget.artist(SpotifyArtist artist) => ShareTarget(
    kind: ShareKind.artist,
    id: artist.id,
    title: artist.name,
    imageUrl: artist.avatarUrl,
  );

  /// Spotify base62 id (22 alphanumeric characters); local playlists
  /// (local_…), "Liked Songs" and the like have no public link.
  static final RegExp _spotifyId = RegExp(r'^[0-9A-Za-z]{22}$');

  /// Whether a publicly accessible link exists; when false, no share entry
  /// should be shown.
  bool get isShareable => _spotifyId.hasMatch(id);

  /// Web link (open.spotify.com) that people without the client can open too.
  String get webUrl => 'https://open.spotify.com/${kind.path}/$id';

  /// Spotify URI, which can be pasted into the client's search box to jump
  /// straight there.
  String get uri => 'spotify:${kind.path}:$id';

  /// Embedded player URL; when [dark] is true it forces the dark theme
  /// (theme=0), otherwise it follows the cover color.
  String embedUrl({bool dark = false}) =>
      'https://open.spotify.com/embed/${kind.path}/$id?utm_source=generator${dark ? '&theme=0' : ''}';

  /// The full iframe embed code, with the same attributes as the official
  /// generator plus a title so screen readers can identify it.
  String embedCode({EmbedSize size = EmbedSize.standard, bool dark = false}) {
    final label = _escapeAttribute('Spotify: $title');
    return '<iframe title="$label" style="border-radius:12px" src="${embedUrl(dark: dark)}" '
        'width="100%" height="${size.height}" frameBorder="0" allowfullscreen="" '
        'allow="autoplay; clipboard-write; encrypted-media; fullscreen; picture-in-picture" loading="lazy"></iframe>';
  }

  /// Escapes HTML attribute values: titles may contain quotes, angle brackets
  /// and &.
  static String _escapeAttribute(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('"', '&quot;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
}

/// A parsed Spotify share link / URI (e.g. `spotify:track:xxx` or
/// `https://open.spotify.com/track/xxx`).
class SpotifyLink {
  final ShareKind kind;
  final String id;

  const SpotifyLink(this.kind, this.id);

  String get uri => 'spotify:${kind.path}:$id';

  static ShareKind? _kindOf(String raw) => switch (raw.toLowerCase()) {
    'track' => ShareKind.track,
    'album' => ShareKind.album,
    'playlist' => ShareKind.playlist,
    'artist' => ShareKind.artist,
    _ => null,
  };

  static SpotifyLink? _build(String rawKind, String rawId) {
    final kind = _kindOf(rawKind);
    if (kind == null) return null;
    final match = RegExp(r'^[0-9A-Za-z]+').firstMatch(rawId);
    final id = match?.group(0) ?? '';
    try {
      SpotifyId.fromBase62(id);
    } on FormatException {
      return null;
    }
    return SpotifyLink(kind, id);
  }

  /// Parses the target from any input text (search box input, share text,
  /// `spotify:track:xxx`, `open.spotify.com` links).
  static SpotifyLink? parse(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;
    if (RustCore.ready) {
      final res = rust.parseSpotifyLink(input: trimmed);
      if (res == null) return null;
      final kind = _kindOf(res.kind);
      return kind == null ? null : SpotifyLink(kind, res.id);
    }

    final uriMatch = RegExp(
      r'spotify:(?:user:[^:\s]+:)?(track|album|playlist|artist):([0-9A-Za-z]+)',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (uriMatch != null) {
      final link = _build(uriMatch.group(1)!, uriMatch.group(2)!);
      if (link != null) return link;
    }

    final urlMatch = RegExp(
      r'(?:open|play)\.spotify\.com/(?:intl-[a-zA-Z-]+/|embed/)?(track|album|playlist|artist)/([0-9A-Za-z]+)',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (urlMatch != null) {
      return _build(urlMatch.group(1)!, urlMatch.group(2)!);
    }
    return null;
  }
}
