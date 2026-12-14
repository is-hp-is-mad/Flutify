/// A playlist the current account can add tracks to (one entry in the "Add to
/// playlist" menu).
class EditablePlaylist {
  /// `spotify:playlist:<id>`.
  final String uri;
  final String name;
  final String coverUrl;

  /// Whether the track given in the query is already in this playlist.
  final bool containsTrack;

  const EditablePlaylist({
    required this.uri,
    required this.name,
    this.coverUrl = '',
    this.containsTrack = false,
  });

  String get id => uri.split(':').last;
}
