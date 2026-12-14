import '../../models/album.dart';
import '../../models/artist.dart';
import '../../models/editable_playlist.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';

/// Abstraction over the remote data source for the library (Your Library).
///
/// LibraryProvider depends only on this: the real implementation picks
/// between the desktop internal APIs ([DesktopLibrarySource]) and the public
/// Web API ([WebApiLibrarySource]) by login method, and tests use an
/// in-memory fake.
/// The four kinds of data are read independently without blocking each
/// other (one kind failing doesn't affect the others).
abstract class LibrarySource {
  /// Whether currently logged in (when not, the fetch methods return empty
  /// lists without sending requests).
  bool get isSignedIn;

  /// The current account's username (canonical user id); empty when not
  /// logged in. Used to tell local caches apart when switching accounts.
  String get accountId;

  /// Liked songs, most recently liked first.
  Future<List<SpotifyTrack>> fetchLikedTracks();

  /// The user's playlists: own + saved (rootlist order), excluding "Liked
  /// Songs".
  Future<List<SpotifyPlaylist>> fetchPlaylists();

  /// Saved albums, newest first.
  Future<List<SpotifyAlbum>> fetchAlbums();

  /// Followed artists, newest first.
  Future<List<SpotifyArtist>> fetchArtists();

  /// Like / unlike (throws [LibrarySourceException] when the write fails).
  Future<void> setTrackLiked(SpotifyTrack track, bool liked);

  /// Save / unsave an album.
  Future<void> setAlbumSaved(SpotifyAlbum album, bool saved);

  /// Follow / unfollow an artist.
  Future<void> setArtistFollowed(SpotifyArtist artist, bool followed);

  /// The account's playlists that [track] can be added to (own +
  /// collaborative), marking whether it's already in each.
  Future<List<EditablePlaylist>> fetchEditablePlaylists(SpotifyTrack track);

  /// Appends [track] to the end of the account playlist [playlistUri]
  /// (throws [LibrarySourceException] when the write fails).
  Future<void> addTrackToPlaylist(String playlistUri, SpotifyTrack track);

  /// Adds / removes a playlist in the account's library (rootlist; same as
  /// the official client's "Add to Your Library").
  Future<void> setPlaylistSaved(SpotifyPlaylist playlist, bool saved);

  /// Creates a playlist [name] in the account (at the top of the library),
  /// writes [tracks] to it in order, and returns the new playlist's URI.
  /// Tracks without a Spotify URI, such as local files, are skipped.
  Future<String> createPlaylist(String name, List<SpotifyTrack> tracks);
}

/// A library read/write failure (network, auth, or a non-2xx API response).
/// Categories of library read/write failures: the UI shows a localized
/// message per category.
enum LibraryErrorKind {
  notSignedIn,
  readFailed,
  writeFailed,
  badResponse,
  partialWrite,
}

/// The step that failed when syncing a playlist to the account: lets the UI
/// say exactly which step failed.
enum LibraryWriteStep {
  /// Adding someone else's playlist to the library (rootlist ADD).
  saveToLibrary,

  /// Creating a playlist in the account.
  createPlaylist,

  /// Adding the newly created playlist to the library.
  addNewToLibrary,

  /// Writing tracks to the new playlist.
  addTracks,
}

class LibrarySourceException implements Exception {
  /// Chinese fallback message (for logs / tests).
  final String message;
  final int? statusCode;
  final LibraryErrorKind kind;

  /// Description of the underlying exception (not translated); when absent
  /// the UI uses the HTTP status code.
  final String? detail;

  /// The step that failed (only set for playlist-sync writes).
  final LibraryWriteStep? step;

  const LibrarySourceException(
    this.message, [
    this.statusCode,
    this.kind = LibraryErrorKind.readFailed,
    this.detail,
    this.step,
  ]);

  @override
  String toString() =>
      statusCode == null ? message : '$message（HTTP $statusCode）';
}
