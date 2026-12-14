import 'track.dart';

/// Track info needed to look up lyrics.
///
/// Spotify's official lyrics only need [trackId]; third-party lyrics
/// databases (LRCLIB) match by title / artist / album / duration.
class LyricsQuery {
  final String trackId;
  final String title;

  /// Multiple artists joined with ", " (same as [SpotifyTrack.artistNames]).
  final String artist;
  final String album;
  final int durationMs;

  const LyricsQuery({
    required this.trackId,
    required this.title,
    this.artist = '',
    this.album = '',
    this.durationMs = 0,
  });

  factory LyricsQuery.fromTrack(SpotifyTrack track) => LyricsQuery(
    trackId: track.id,
    title: track.name,
    artist: track.artistNames,
    album: track.album?.name ?? '',
    durationMs: track.durationMs,
  );

  /// The first artist: LRCLIB's artist_name usually only lists the lead
  /// singer, so including collaborators makes matches fail.
  String get primaryArtist {
    final i = artist.indexOf(', ');
    return i < 0 ? artist : artist.substring(0, i);
  }
}
