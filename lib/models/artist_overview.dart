import 'album.dart';
import 'artist.dart';
import 'image.dart';
import 'playlist.dart';

/// Extra info for the artist page (desktop session `queryArtistOverview`):
/// header image, bio, monthly listeners, latest release, album / single
/// groups, similar artists, and two groups of artist-related playlists. The
/// public Web API has none of these fields; each section is hidden when
/// empty.
class ArtistOverview {
  final List<SpotifyImage> headerImages;
  final String biography;
  final int? monthlyListeners;
  final SpotifyAlbum? latestRelease;
  final List<SpotifyAlbum> albums;
  final List<SpotifyAlbum> singles;
  final List<SpotifyArtist> relatedArtists;

  /// The web player's "Featuring xx": playlists Spotify made for this artist
  /// (`relatedContent.featuringV2`).
  final List<SpotifyPlaylist> featuringPlaylists;

  /// The web player's "Discovered on": playlists that include this artist
  /// (`relatedContent.discoveredOnV2`).
  final List<SpotifyPlaylist> discoveredOnPlaylists;

  const ArtistOverview({
    this.headerImages = const [],
    this.biography = '',
    this.monthlyListeners,
    this.latestRelease,
    this.albums = const [],
    this.singles = const [],
    this.relatedArtists = const [],
    this.featuringPlaylists = const [],
    this.discoveredOnPlaylists = const [],
  });

  String get headerImageUrl =>
      headerImages.isNotEmpty ? headerImages.first.url : '';
}
