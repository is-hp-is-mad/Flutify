import 'package:flutify_app/models/album.dart';
import 'package:flutify_app/models/artist.dart';
import 'package:flutify_app/models/editable_playlist.dart';
import 'package:flutify_app/models/playlist.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/services/library/library_source.dart';

/// In-memory [LibrarySource]: simulates the account library, records write
/// calls, and can inject read / write failures.
class FakeLibrarySource implements LibrarySource {
  @override
  bool isSignedIn;

  @override
  String accountId;

  List<SpotifyTrack> likedTracks;
  List<SpotifyPlaylist> playlists;
  List<SpotifyAlbum> albums;
  List<SpotifyArtist> artists;

  /// When set, reads of the corresponding category throw this exception.
  Object? likedError;
  Object? playlistsError;

  /// When set, write operations throw this exception.
  Object? writeError;

  /// Write log: `like:<id>` / `unlike:<id>` / `follow:<id>` etc. (action:track
  /// / album / artist id).
  final List<String> writes = [];

  /// Number of times fetchLikedTracks has been called.
  int likedFetches = 0;

  FakeLibrarySource({
    this.isSignedIn = true,
    this.accountId = 'tester',
    this.likedTracks = const [],
    this.playlists = const [],
    this.albums = const [],
    this.artists = const [],
  });

  @override
  Future<List<SpotifyTrack>> fetchLikedTracks() async {
    likedFetches++;
    if (likedError != null) throw likedError!;
    return likedTracks;
  }

  @override
  Future<List<SpotifyPlaylist>> fetchPlaylists() async {
    if (playlistsError != null) throw playlistsError!;
    return playlists;
  }

  @override
  Future<List<SpotifyAlbum>> fetchAlbums() async => albums;

  @override
  Future<List<SpotifyArtist>> fetchArtists() async => artists;

  @override
  Future<void> setTrackLiked(SpotifyTrack track, bool liked) async {
    if (writeError != null) throw writeError!;
    writes.add('${liked ? 'like' : 'unlike'}:${track.id}');
  }

  @override
  Future<void> setAlbumSaved(SpotifyAlbum album, bool saved) async {
    if (writeError != null) throw writeError!;
    writes.add('${saved ? 'save' : 'unsave'}:${album.id}');
  }

  @override
  Future<void> setArtistFollowed(SpotifyArtist artist, bool followed) async {
    if (writeError != null) throw writeError!;
    writes.add('${followed ? 'follow' : 'unfollow'}:${artist.id}');
  }

  /// Editable playlists in the account; reads throw once [editableError] is
  /// set.
  List<EditablePlaylist> editable = const [];
  Object? editableError;

  @override
  Future<List<EditablePlaylist>> fetchEditablePlaylists(
    SpotifyTrack track,
  ) async {
    if (editableError != null) throw editableError!;
    return editable;
  }

  @override
  Future<void> addTrackToPlaylist(
    String playlistUri,
    SpotifyTrack track,
  ) async {
    if (writeError != null) throw writeError!;
    writes.add('add:$playlistUri:${track.id}');
  }

  /// When set, [setPlaylistSaved] throws this exception (takes precedence over
  /// [writeError]).
  Object? playlistSaveError;

  @override
  Future<void> setPlaylistSaved(SpotifyPlaylist playlist, bool saved) async {
    if (playlistSaveError != null) throw playlistSaveError!;
    if (writeError != null) throw writeError!;
    writes.add('${saved ? 'savePlaylist' : 'unsavePlaylist'}:${playlist.id}');
  }

  int _created = 0;

  /// When set, [createPlaylist] throws this exception (takes precedence over
  /// [writeError]).
  Object? createError;

  @override
  Future<String> createPlaylist(String name, List<SpotifyTrack> tracks) async {
    if (createError != null) throw createError!;
    if (writeError != null) throw writeError!;
    final id = 'created${++_created}';
    writes.add('create:$name:${tracks.map((t) => t.id).join(',')}');
    return 'spotify:playlist:$id';
  }
}
