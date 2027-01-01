import 'album.dart';
import 'artist.dart';
import 'image.dart';
import 'track.dart';

/// A podcast show.
///
/// Data source: the server-rendered state of the open.spotify.com show page
/// (see `PodcastService`); needs no login and is not affected by Web API rate
/// limits on the desktop client_id.
class PodcastShow {
  final String id;
  final String uri;
  final String name;
  final String publisher;
  final String description;
  final List<SpotifyImage> images;

  /// The latest page of episodes (the show page only includes about the 12
  /// most recent).
  final List<PodcastEpisode> episodes;

  const PodcastShow({
    required this.id,
    required this.uri,
    required this.name,
    this.publisher = '',
    this.description = '',
    this.images = const [],
    this.episodes = const [],
  });

  String get coverUrl => images.isEmpty ? '' : images.first.url;

  /// Parses a Spotify Web API `/search?type=show` item.
  factory PodcastShow.fromWebJson(Map<String, dynamic> json) {
    final id = json['id']?.toString() ?? '';
    final uri =
        json['uri']?.toString() ?? (id.isNotEmpty ? 'spotify:show:$id' : '');
    final rawImages = json['images'];
    final images = rawImages is List
        ? rawImages
              .whereType<Map<String, dynamic>>()
              .map(SpotifyImage.fromJson)
              .where((img) => img.url.isNotEmpty)
              .toList()
        : const <SpotifyImage>[];
    return PodcastShow(
      id: id,
      uri: uri,
      name: json['name']?.toString() ?? '',
      publisher: json['publisher']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      images: images,
    );
  }
}

/// A podcast episode.
class PodcastEpisode {
  final String id;
  final String uri;
  final String name;
  final String description;
  final int durationMs;
  final String releaseDate;
  final List<SpotifyImage> images;

  /// The show it belongs to (used in list items for the subtitle and as the
  /// cover fallback).
  final String showUri;
  final String showName;

  /// 30-second preview (`p.scdn.co/mp3-preview/...`); empty string when there
  /// is none.
  final String previewUrl;

  /// Resume position (ms); 0 means not started.
  final int resumeMs;

  /// Fully played.
  final bool played;

  const PodcastEpisode({
    required this.id,
    required this.uri,
    required this.name,
    this.description = '',
    this.durationMs = 0,
    this.releaseDate = '',
    this.images = const [],
    this.showUri = '',
    this.showName = '',
    this.previewUrl = '',
    this.resumeMs = 0,
    this.played = false,
  });

  String get coverUrl => images.isEmpty ? '' : images.first.url;

  /// Maps to the playback layer's generic track model: uri keeps the
  /// `spotify:episode:` prefix, and the audio loader uses it to take the
  /// episode protocol path (mercury metadata -> CDN).
  SpotifyTrack toTrack() => SpotifyTrack(
    id: id,
    name: name,
    uri: uri,
    artists: [SpotifyArtist(id: '', name: showName)],
    album: SpotifyAlbum(id: '', name: showName, images: images),
    durationMs: durationMs,
    previewUrl: previewUrl.isEmpty ? null : previewUrl,
  );
}
