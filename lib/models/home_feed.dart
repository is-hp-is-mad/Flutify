import 'album.dart';
import 'artist.dart';
import 'image.dart';
import 'playlist.dart';

/// Home page data (the same Pathfinder `home` query as the official client,
/// rebuilt section by section).
///
/// The structure matches the official desktop app:
/// - [chips]: filter chips at the top (Music / Podcasts...); selecting one
///   re-requests with its facet;
/// - [shortcuts]: the shortcut grid at the top (up to 8, including "Liked
///   Songs");
/// - [sections]: sections from top to bottom (shelves / recently played /
///   recommendation feed).
class HomeFeed {
  /// Greeting from the server based on time zone (e.g. "Good morning"); when
  /// empty the UI generates one from local time.
  final String greeting;
  final List<HomeChip> chips;
  final List<HomeItem> shortcuts;
  final List<HomeSection> sections;

  const HomeFeed({
    this.greeting = '',
    this.chips = const [],
    this.shortcuts = const [],
    this.sections = const [],
  });

  static const HomeFeed empty = HomeFeed();

  bool get isEmpty => shortcuts.isEmpty && sections.isEmpty;
}

/// A filter chip; once selected, secondary chips [subChips] may appear (e.g.
/// subcategories under "Music").
class HomeChip {
  /// Used as the facet parameter of the home query, e.g. `music-chip`.
  final String id;
  final String label;
  final List<HomeChip> subChips;

  const HomeChip({
    required this.id,
    required this.label,
    this.subChips = const [],
  });
}

/// How a section is displayed.
enum HomeSectionKind {
  /// A regular shelf (horizontally scrolling cards).
  shelf,

  /// The "Recently played" shelf.
  recents,

  /// Recommendation feed: the official desktop app merges all FeedBaseline
  /// sections into one grid, with the recommendation reason above each card.
  feed,
}

class HomeSection {
  /// `spotify:section:...`; "Show all" uses it to find the same section
  /// again.
  final String uri;
  final HomeSectionKind kind;
  final String title;
  final String subtitle;

  /// Artist avatars next to the title (e.g. "Similar to Clean Bandit").
  final SpotifyArtist? headerArtist;
  final List<HomeItem> items;

  /// Total item count of the section on the server (shows "Show all" when
  /// larger than [items]).
  final int totalCount;

  const HomeSection({
    required this.uri,
    required this.kind,
    required this.title,
    this.subtitle = '',
    this.headerArtist,
    required this.items,
    this.totalCount = 0,
  });

  bool get hasMore => totalCount > items.length;
}

/// Entity type of a home item.
enum HomeItemKind { playlist, album, artist, likedSongs, podcast, episode }

/// One item on the home page (a card / shortcut).
///
/// Openable entities keep their original model ([playlist] / [album] /
/// [artist]) and tapping goes straight to the details page; podcasts and
/// episodes are display only.
class HomeItem {
  final HomeItemKind kind;
  final String uri;
  final String title;
  final String subtitle;
  final List<SpotifyImage> images;

  /// Recommendation reason above a feed card (e.g. "Made for you", "Similar
  /// to Vicetone").
  final String reason;

  /// Artist avatars next to the recommendation reason.
  final SpotifyArtist? reasonArtist;

  final SpotifyPlaylist? playlist;
  final SpotifyAlbum? album;
  final SpotifyArtist? artist;

  /// URI of the show the episode belongs to (`spotify:show:...`); only
  /// [HomeItemKind.episode] may have one.
  final String parentUri;

  const HomeItem({
    required this.kind,
    required this.uri,
    required this.title,
    this.subtitle = '',
    this.images = const [],
    this.reason = '',
    this.reasonArtist,
    this.playlist,
    this.album,
    this.artist,
    this.parentUri = '',
  });

  String get imageUrl => images.isEmpty ? '' : images.first.url;

  bool get isCircular => kind == HomeItemKind.artist;

  /// Types whose details page can be opened in the app (podcast show pages
  /// are supported; episodes open their show).
  bool get isOpenable => true;

  HomeItem withReason(String reason, SpotifyArtist? artist) => HomeItem(
    kind: kind,
    uri: uri,
    title: title,
    subtitle: subtitle,
    images: images,
    reason: reason,
    reasonArtist: artist,
    playlist: playlist,
    album: album,
    artist: this.artist,
    parentUri: parentUri,
  );
}
