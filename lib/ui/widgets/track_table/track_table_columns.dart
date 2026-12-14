import 'package:flutter/foundation.dart';

/// Column layout of the desktop track table; the header ([TrackTableHeader])
/// and every row (TrackTile) share one instance so columns line up.
///
/// Columns from left to right: index / cover · title (with artist on a second
/// line in list view) · artist (compact view only) · album · date added ·
/// heart · duration · ⋯
///
/// Columns collapse with width (as in the Spotify desktop app, the narrower
/// it gets, the sooner the info columns on the right hide):
/// - Date added: width ≥ [addedAtMinWidth] and the playlist has added times;
/// - Album: width ≥ [albumMinWidth];
/// - Artist column: in compact view, width ≥ [artistMinWidth]; when narrower,
///   the artist goes back under the title.
@immutable
class TrackTableColumns {
  /// Compact view: no cover, shorter rows.
  final bool compact;
  final bool artist;
  final bool album;
  final bool addedAt;

  const TrackTableColumns({
    this.compact = false,
    this.artist = false,
    this.album = false,
    this.addedAt = false,
  });

  static const double addedAtMinWidth = 880;
  static const double albumMinWidth = 640;
  static const double artistMinWidth = 560;

  /// Horizontal row padding (same as TrackTile).
  static const double horizontalPadding = 16;

  /// Index column width (compact view and the header's `#`); in list view
  /// this cell is the 48 cover.
  static const double indexWidth = 32;
  static const double coverWidth = 48;
  static const double leadGap = 14;
  static const double addedAtWidth = 120;
  static const double durationWidth = 52;

  /// Heart / ⋯ button cell (same as TrackTile's fixed hover button cell).
  static const double actionWidth = 40;

  static const int titleFlex = 4;
  static const int artistFlex = 3;
  static const int albumFlex = 3;

  factory TrackTableColumns.forWidth(
    double width, {
    required bool compact,
    required bool hasAddedAt,
  }) => TrackTableColumns(
    compact: compact,
    artist: compact && width >= artistMinWidth,
    album: width >= albumMinWidth,
    addedAt: hasAddedAt && width >= addedAtMinWidth,
  );

  double get leadWidth => compact ? indexWidth : coverWidth;

  @override
  bool operator ==(Object other) =>
      other is TrackTableColumns &&
      other.compact == compact &&
      other.artist == artist &&
      other.album == album &&
      other.addedAt == addedAt;

  @override
  int get hashCode => Object.hash(compact, artist, album, addedAt);
}
