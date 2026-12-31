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
  final Future<void> Function() beforeRead;

  SessionLibrarySource({
    required this.desktop,
    required this.web,
    required this.beforeRead,
    required this._useDesktop,
  });

  LibrarySource get _current => _useDesktop() ? desktop() : web;

  Future<LibrarySource> _readSource() async {
    await beforeRead();
    return _current;
  }

  @override
  bool get isSignedIn => _current.isSignedIn;

  @override
  String get accountId => _current.accountId;

  @override
  Future<List<SpotifyTrack>> fetchLikedTracks() async =>
      (await _readSource()).fetchLikedTracks();

  @override
  Future<List<SpotifyPlaylist>> fetchPlaylists() async =>
      (await _readSource()).fetchPlaylists();

  @override
  Future<List<SpotifyAlbum>> fetchAlbums() async =>
      (await _readSource()).fetchAlbums();

  @override
  Future<List<SpotifyArtist>> fetchArtists() async =>
      (await _readSource()).fetchArtists();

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
  Future<List<EditablePlaylist>> fetchEditablePlaylists(
    SpotifyTrack track,
  ) async => (await _readSource()).fetchEditablePlaylists(track);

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
