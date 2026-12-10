import 'album.dart';
import 'artist.dart';
import 'image.dart';
import 'playlist.dart';

/// 艺人主页的附加信息（桌面版会话 `queryArtistOverview`）：头图、简介、月听众、
/// 最新发行、专辑 / 单曲分组、类似艺人，以及艺人相关的两组歌单。公开 Web API 没有这些字段，为空时各分区隐藏。
class ArtistOverview {
  final List<SpotifyImage> headerImages;
  final String biography;
  final int? monthlyListeners;
  final SpotifyAlbum? latestRelease;
  final List<SpotifyAlbum> albums;
  final List<SpotifyAlbum> singles;
  final List<SpotifyArtist> relatedArtists;

  /// 网页版「演出者：xx」（Featuring xx）：Spotify 为这位艺人编的歌单（`relatedContent.featuringV2`）。
  final List<SpotifyPlaylist> featuringPlaylists;

  /// 网页版「含有此艺人的歌单」（Discovered on）：收录这位艺人的歌单（`relatedContent.discoveredOnV2`）。
  final List<SpotifyPlaylist> discoveredOnPlaylists;

  const ArtistOverview({
    this.headerImages = const [],
    this.biography = '',
    this.monthlyListeners,
    this.latestRelease,
    this.albums = const [],
    this.singles = const [],
    this.relatedArtists = const [],
    this.featuringPlaylists = const [],
    this.discoveredOnPlaylists = const [],
  });

  String get headerImageUrl => headerImages.isNotEmpty ? headerImages.first.url : '';
}
