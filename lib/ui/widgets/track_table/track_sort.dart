import 'package:flutter/foundation.dart';

import '../../../core/utils/pinyin_sort.dart';
import '../../../models/playback_context.dart';
import '../../../models/track.dart';

/// Sort field for a track list; [custom] is the playlist's original order.
enum TrackSortKey { custom, title, artist, album, addedAt, duration }

/// Sorting and filtering of a track list (the playlist page's `排序方式`
/// menu, column header taps, search within the playlist).
/// The playlist page's choice is stored per playlist in preferences,
/// persisted via [encode] / [decode].
///
/// Rules:
/// - Column header taps: the first tap uses the column's natural direction
///   (text A→Z, date added newest→oldest, duration short→long), the second
///   reverses it, the third goes back to custom order;
/// - Stable sort: equal values keep their original order (Dart's sort is not
///   stable, so the index is the tiebreaker);
/// - Text comparison ignores case; tracks without a date added always sort
///   last.
@immutable
class TrackSort {
  final TrackSortKey key;
  final bool descending;

  const TrackSort(this.key, {this.descending = false});

  static const TrackSort custom = TrackSort(TrackSortKey.custom);

  /// Direction used the first time this field is selected.
  static TrackSort initial(TrackSortKey key) =>
      TrackSort(key, descending: key == TrackSortKey.addedAt);

  /// Persisted form: the field name, with `:desc` appended for descending
  /// (e.g. `addedAt:desc`); custom order is not stored and returns null.
  String? encode() => key == TrackSortKey.custom
      ? null
      : descending
      ? '${key.name}:desc'
      : key.name;

  /// The inverse of [encode]; null, unknown fields and other bad data all
  /// fall back to custom order.
  static TrackSort decode(String? raw) {
    final parts = (raw ?? '').split(':');
    final key = TrackSortKey.values.asNameMap()[parts.first];
    if (key == null || key == TrackSortKey.custom) return custom;
    return TrackSort(key, descending: parts.length > 1 && parts[1] == 'desc');
  }

  /// The sort after tapping the column header [tapped].
  TrackSort tap(TrackSortKey tapped) {
    if (tapped != key) return initial(tapped);
    if (descending == initial(tapped).descending) {
      return TrackSort(key, descending: !descending);
    }
    return custom;
  }

  /// How the official Spotify Desktop client writes this sort (the
  /// `context.metadata["sorting.criteria"]` sent over Connect).
  ///
  /// Every sort key uses the exact string table from Spotify Desktop, and
  /// [_compare] applies the matching tie-breakers (`album_title`,
  /// `album_disc_number`, `album_track_number`, `original_index`).
  String get spotifySortingCriteria => switch (key) {
    TrackSortKey.custom => '',
    TrackSortKey.title =>
      descending ? 'title DESC,original_index' : 'title,original_index',
    TrackSortKey.duration =>
      descending ? 'duration DESC,original_index' : 'duration,original_index',
    TrackSortKey.artist =>
      descending
          ? 'artist_name DESC,album_title,album_disc_number,album_track_number,original_index'
          : 'artist_name,album_title,album_disc_number,album_track_number,original_index',
    TrackSortKey.album =>
      descending
          ? 'album_title DESC,artist_name,album_disc_number,album_track_number,original_index'
          : 'album_title,artist_name,album_disc_number,album_track_number,original_index',
    TrackSortKey.addedAt =>
      descending
          ? 'added_at DESC,album_title,album_disc_number,album_track_number,original_index'
          : 'added_at,album_title,album_disc_number,album_track_number,original_index',
  };

  /// Parses an official `context.metadata["sorting.criteria"]` string into a
  /// [TrackSort], or returns null when empty / unsupported.
  static TrackSort? fromSpotifyCriteria(String criteria) {
    final primary = criteria.split(',').first.trim();
    if (primary.isEmpty) return null;
    final parts = primary.split(RegExp(r'\s+'));
    final field = parts.first.toLowerCase();
    final desc = parts.length > 1 && parts[1].toUpperCase() == 'DESC';
    return switch (field) {
      'title' => TrackSort(TrackSortKey.title, descending: desc),
      'duration' => TrackSort(TrackSortKey.duration, descending: desc),
      'artist_name' ||
      'album_artist_name' => TrackSort(TrackSortKey.artist, descending: desc),
      'album_title' => TrackSort(TrackSortKey.album, descending: desc),
      'added_at' => TrackSort(TrackSortKey.addedAt, descending: desc),
      _ => null,
    };
  }

  /// Tags a context played in this sort: [original] is the list before
  /// sorting (the playlist's own order).
  PlaybackContext mark(PlaybackContext context, List<SpotifyTrack> original) =>
      context.withReordered(
        this != custom,
        sortingCriteria: spotifySortingCriteria,
        originalOrder: original,
      );

  /// The sort actually applied to [tracks]: sorting by date added falls back
  /// to custom order when no track has an added time (generated playlists /
  /// not fetched yet).
  TrackSort availableFor(List<SpotifyTrack> tracks) =>
      key == TrackSortKey.addedAt && !tracks.any((t) => t.addedAt != null)
      ? custom
      : this;

  /// Returns the indices of [tracks] in sorted order (stable by original
  /// index).
  List<int> sortIndices(List<SpotifyTrack> tracks) {
    final indices = [for (var i = 0; i < tracks.length; i++) i];
    if (key == TrackSortKey.custom) return indices;
    indices.sort((a, b) {
      final byKey = _compare(tracks[a], tracks[b]);
      return byKey != 0 ? byKey : a.compareTo(b);
    });
    return indices;
  }

  List<SpotifyTrack> apply(List<SpotifyTrack> tracks) {
    if (key == TrackSortKey.custom) return tracks;
    return [for (final i in sortIndices(tracks)) tracks[i]];
  }

  int _compare(SpotifyTrack a, SpotifyTrack b) {
    final sign = descending ? -1 : 1;
    switch (key) {
      case TrackSortKey.custom:
        return 0;
      case TrackSortKey.title:
        return sign * _text(a.name, b.name);
      case TrackSortKey.artist:
        final byArtist = sign * _text(a.artistNames, b.artistNames);
        if (byArtist != 0) return byArtist;
        return _compareAlbumDiscTrack(a, b);
      case TrackSortKey.album:
        final byAlbum = sign * _text(a.album?.name ?? '', b.album?.name ?? '');
        if (byAlbum != 0) return byAlbum;
        final byArtist = _text(a.artistNames, b.artistNames);
        if (byArtist != 0) return byArtist;
        return _compareDiscTrack(a, b);
      case TrackSortKey.duration:
        return sign * a.durationMs.compareTo(b.durationMs);
      case TrackSortKey.addedAt:
        final (x, y) = (a.addedAt, b.addedAt);
        if (x == null || y == null) {
          final byNull = (x == null ? 1 : 0) - (y == null ? 1 : 0);
          if (byNull != 0) return byNull;
        } else {
          final byAdded = sign * x.compareTo(y);
          if (byAdded != 0) return byAdded;
        }
        return _compareAlbumDiscTrack(a, b);
    }
  }

  static int _compareAlbumDiscTrack(SpotifyTrack a, SpotifyTrack b) {
    final byAlbum = _text(a.album?.name ?? '', b.album?.name ?? '');
    if (byAlbum != 0) return byAlbum;
    return _compareDiscTrack(a, b);
  }

  static int _compareDiscTrack(SpotifyTrack a, SpotifyTrack b) {
    final byDisc = a.discNumber.compareTo(b.discNumber);
    if (byDisc != 0) return byDisc;
    return a.trackNumber.compareTo(b.trackNumber);
  }

  static int _text(String a, String b) => compareByPinyin(a, b);

  /// Search within the playlist: title / artist / album contains [query]
  /// (ignoring case and surrounding whitespace).
  static List<SpotifyTrack> filter(List<SpotifyTrack> tracks, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return tracks;
    return tracks
        .where(
          (t) =>
              t.name.toLowerCase().contains(q) ||
              t.artistNames.toLowerCase().contains(q) ||
              (t.album?.name.toLowerCase().contains(q) ?? false),
        )
        .toList();
  }

  @override
  bool operator ==(Object other) =>
      other is TrackSort && other.key == key && other.descending == descending;

  @override
  int get hashCode => Object.hash(key, descending);
}
