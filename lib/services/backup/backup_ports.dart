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
      // The mark belongs to one playlist ID, so a playlist that only has the
      // same name doesn't pass its mark on
      publicAccess:
          base.publicAccess ??
          (base.id == incoming.id ? incoming.publicAccess : null),
    );
  }

  /// Whether two playlists count as one: the same ID, or the same name when
  /// neither is known to be public.
  ///
  /// A public playlist stands for whatever its ID shows on Spotify right now,
  /// so tracks of another playlist with the same name must not be mixed in.
  static bool isSamePlaylist(SpotifyPlaylist a, SpotifyPlaylist b) {
    if (a.id.isNotEmpty && a.id == b.id) return true;
    if (a.publicAccess == true || b.publicAccess == true) return false;
    final name = a.name.trim().toLowerCase();
    return name.isNotEmpty && name == b.name.trim().toLowerCase();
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
