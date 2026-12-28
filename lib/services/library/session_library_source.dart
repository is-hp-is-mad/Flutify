import '../../models/album.dart';
import '../../models/artist.dart';
import '../../models/editable_playlist.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import 'library_source.dart';

/// Facade that switches between the two library implementations based on the
/// current login session:
/// desktop OAuth sessions use [desktop] (internal APIs), all other sessions
/// use [web] (public Web API).
/// The check happens on each call, so nothing needs rebuilding after logging
/// in / out or switching login methods.
class SessionLibrarySource implements LibrarySource {
  final LibrarySource Function() desktop;
  final LibrarySource web;
  final bool Function() _useDesktop;

  SessionLibrarySource({
    required this.desktop,
    required this.web,
    required this._useDesktop,
  });

  LibrarySource get _current => _useDesktop() ? desktop() : web;

  @override
  bool get isSignedIn => _current.isSignedIn;

  @override
  String get accountId => _current.accountId;

  @override
  Future<List<SpotifyTrack>> fetchLikedTracks() => _current.fetchLikedTracks();

  @override
  Future<List<SpotifyPlaylist>> fetchPlaylists() => _current.fetchPlaylists();

  @override
  Future<List<SpotifyAlbum>> fetchAlbums() => _current.fetchAlbums();

  @override
  Future<List<SpotifyArtist>> fetchArtists() => _current.fetchArtists();

  @override
  Future<void> setTrackLiked(SpotifyTrack track, bool liked) =>
      _current.setTrackLiked(track, liked);

  @override
  Future<void> setAlbumSaved(SpotifyAlbum album, bool saved) =>
      _current.setAlbumSaved(album, saved);

  @override
  Future<void> setArtistFollowed(SpotifyArtist artist, bool followed) =>
      _current.setArtistFollowed(artist, followed);

  @override
  Future<List<EditablePlaylist>> fetchEditablePlaylists(SpotifyTrack track) =>
      _current.fetchEditablePlaylists(track);

  @override
  Future<void> addTrackToPlaylist(String playlistUri, SpotifyTrack track) =>
      _current.addTrackToPlaylist(playlistUri, track);

  @override
  Future<void> setPlaylistSaved(SpotifyPlaylist playlist, bool saved) =>
      _current.setPlaylistSaved(playlist, saved);

  @override
  Future<String> createPlaylist(String name, List<SpotifyTrack> tracks) =>
      _current.createPlaylist(name, tracks);
}
