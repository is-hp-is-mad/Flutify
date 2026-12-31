import 'package:flutter/foundation.dart';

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

  /// How the official client writes this sort (the `sorting.criteria` sent to
  /// the remote device when picking a track over Connect).
  ///
  /// Only sorts that match the local order exactly are written: by title and
  /// by duration (ties keep the original order, matching the official
  /// `title,original_index` and `duration,original_index`). The official
  /// artist / album / added_at sorts also break ties by album, disc and track
  /// number, fields we do not have locally, so the orders would differ.
  /// Those return an empty string, and the remote plays the list in the order
  /// it was sent.
  String get spotifySortingCriteria => switch (key) {
    TrackSortKey.title =>
      descending ? 'title DESC,original_index' : 'title,original_index',
    TrackSortKey.duration =>
      descending ? 'duration DESC,original_index' : 'duration,original_index',
    _ => '',
  };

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

  List<SpotifyTrack> apply(List<SpotifyTrack> tracks) {
    if (key == TrackSortKey.custom) return tracks;
    final indexed = [for (var i = 0; i < tracks.length; i++) (i, tracks[i])];
    indexed.sort((a, b) {
      final byKey = _compare(a.$2, b.$2);
      return byKey != 0 ? byKey : a.$1.compareTo(b.$1);
    });
    return [for (final e in indexed) e.$2];
  }

  int _compare(SpotifyTrack a, SpotifyTrack b) {
    final sign = descending ? -1 : 1;
    switch (key) {
      case TrackSortKey.custom:
        return 0;
      case TrackSortKey.title:
        return sign * _text(a.name, b.name);
      case TrackSortKey.artist:
        return sign * _text(a.artistNames, b.artistNames);
      case TrackSortKey.album:
        return sign * _text(a.album?.name ?? '', b.album?.name ?? '');
      case TrackSortKey.duration:
        return sign * a.durationMs.compareTo(b.durationMs);
      case TrackSortKey.addedAt:
        final (x, y) = (a.addedAt, b.addedAt);
        if (x == null || y == null) {
          return (x == null ? 1 : 0) - (y == null ? 1 : 0);
        }
        return sign * x.compareTo(y);
    }
  }

  static int _text(String a, String b) =>
      a.toLowerCase().compareTo(b.toLowerCase());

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
