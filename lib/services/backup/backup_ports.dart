import 'package:flutter/foundation.dart';

import '../../models/app_preferences.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';

/// Local library read/write port needed by the playlist backup service
/// (decouples `services/backup` from `LibraryProvider`).
abstract interface class BackupLibraryPort implements Listenable {
  static const String likedSongsId = 'liked_songs_collection';

  /// Merges two overlapping playlists (same ID or same name): keeps the
  /// primary playlist's ID and cover metadata, and merges tracks deduplicated
  /// by ID / URI.
  static SpotifyPlaylist mergePlaylists(
    SpotifyPlaylist base,
    SpotifyPlaylist incoming,
  ) {
    final seen = <String>{};
    final mergedTracks = <SpotifyTrack>[];
    for (final t in [...base.tracks, ...incoming.tracks]) {
      final key = t.id.isNotEmpty ? t.id : t.uri;
      if (key.isEmpty || seen.add(key)) {
        mergedTracks.add(t);
      }
    }
    final maxTotal = [
      mergedTracks.length,
      base.totalTracks,
      incoming.totalTracks,
    ].reduce((a, b) => a > b ? a : b);
    return base.copyWith(
      name: base.name.isNotEmpty ? base.name : incoming.name,
      description: base.description.isNotEmpty
          ? base.description
          : incoming.description,
      images: base.images.isNotEmpty ? base.images : incoming.images,
      tracks: mergedTracks,
      totalTracks: mergedTracks.isNotEmpty ? mergedTracks.length : maxTotal,
    );
  }

  bool get isLoading;
  String? get loadError;
  List<SpotifyTrack> get likedTracks;
  List<SpotifyPlaylist> get playlists;

  int likeTracks(List<SpotifyTrack> tracks);
  void upsertLocalPlaylists(List<SpotifyPlaylist> playlists);
}

/// Preference read port needed by the playlist backup service (decouples
/// `services/backup` from `PreferencesProvider`).
abstract interface class BackupPreferencesPort implements Listenable {
  AppPreferences get prefs;
}
