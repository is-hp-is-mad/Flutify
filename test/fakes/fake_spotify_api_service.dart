import 'package:flutify_app/models/album.dart';
import 'package:flutify_app/models/category.dart';
import 'package:flutify_app/models/device.dart';
import 'package:flutify_app/models/home_feed.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/playlist.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/models/user_profile.dart';
import 'package:flutify_app/services/library/library_source.dart';
import 'package:flutify_app/services/spotify_api_service.dart';

/// Data service for UI tests: library, lyrics and album tracks come from
/// memory; other methods keep the real implementation
/// (when signed out they return empty lists / throw
/// [SpotifyDataException.notSignedIn], without making network requests).
///
/// Passing [homeFeed] counts as signed in: home returns that data, while
/// user / category / device return empty values, again with no network
/// requests.
class FakeSpotifyApiService extends SpotifyApiService {
  /// When empty, the real session library is used (empty when signed out).
  final LibrarySource? librarySource;

  /// Track id → lyrics.
  final Map<String, SpotifyLyrics> lyricsById;

  /// Album id → tracks.
  final Map<String, List<SpotifyTrack>> albumTracks;

  /// Playlist id → playlist (tracks include details).
  final Map<String, SpotifyPlaylist> playlists;

  /// Home data; non-null counts as signed in.
  final HomeFeed? homeFeed;

  FakeSpotifyApiService(
    super.storage, {
    this.librarySource,
    this.lyricsById = const {},
    this.albumTracks = const {},
    this.playlists = const {},
    this.homeFeed,
  });

  bool get _signedIn => homeFeed != null;

  @override
  bool get isConfigured => _signedIn || super.isConfigured;

  @override
  LibrarySource get library => librarySource ?? super.library;

  @override
  Future<HomeFeed> getHome({String facet = ''}) async =>
      homeFeed ?? await super.getHome(facet: facet);

  @override
  Future<SpotifyUser> getCurrentUser() async =>
      _signedIn ? SpotifyUser.guest : await super.getCurrentUser();

  @override
  Future<List<SpotifyCategory>> getCategories() async =>
      _signedIn ? const [] : await super.getCategories();

  @override
  Future<List<SpotifyDevice>> getDevices() async =>
      _signedIn ? const [] : await super.getDevices();

  @override
  Future<SpotifyLyrics> getLyrics(String trackId) async =>
      lyricsById[trackId] ?? const SpotifyLyrics();

  @override
  Future<List<SpotifyTrack>> getAlbumTracks(SpotifyAlbum album) async =>
      albumTracks[album.id] ?? const [];

  @override
  Future<SpotifyPlaylist> getPlaylist(String id) async =>
      playlists[id] ?? await super.getPlaylist(id);
}
