import 'dart:typed_data';

import 'album.dart';
import 'artist.dart';
import 'image.dart';
import 'track.dart';

/// In-memory model of the official vertical-swipe discovery feed (Watch
/// Feed): parsed entirely from server components, with no JSON
/// serialization.
/// See docs/DISCOVERY_FEED_ANALYSIS.md for the protocol and field sources.

/// Entry card: a portrait video card under "Discover something new" or
/// `Explore <artist>` on the search page.
class WatchFeedEntry {
  /// Card title, usually the tag itself, e.g. "#mellow indie", "Similar to
  /// Rick Astley".
  final String title;
  final String subtitle;
  final String overline;

  /// The feed opened on tap, e.g.
  /// `spotify:watch-feed:discovery-feed:<id>?firstItemUris=…`.
  final String feedUri;

  /// The feed's first track (played first on entry).
  final String firstItemUri;

  /// Thumbnail of the video's first frame.
  final String thumbnailUrl;

  /// Muted looping Canvas video on the card (may be empty).
  final String videoUrl;

  /// Album cover of the first track (fallback when the thumbnail is missing).
  final String coverUrl;

  final String accessibilityText;

  const WatchFeedEntry({
    required this.title,
    required this.feedUri,
    this.subtitle = '',
    this.overline = '',
    this.firstItemUri = '',
    this.thumbnailUrl = '',
    this.videoUrl = '',
    this.coverUrl = '',
    this.accessibilityText = '',
  });

  /// Card image: the video's first frame if available, otherwise the cover.
  String get imageUrl => thumbnailUrl.isNotEmpty ? thumbnailUrl : coverUrl;
}

/// A group of entry cards (one horizontally scrolling row).
class WatchFeedShelf {
  final String title;
  final List<WatchFeedEntry> entries;

  const WatchFeedShelf({required this.title, required this.entries});
}

/// Item visual type.
enum WatchFeedVisualKind {
  /// Official Canvas portrait looping video.
  canvas,

  /// No video: album cover card + dominant-color background + waveform
  /// animation.
  trackPreview,

  /// Static image filling the card.
  image,

  /// Vertical gradient.
  gradient,
}

/// Item visual.
class WatchFeedVisual {
  final WatchFeedVisualKind kind;

  /// Canvas video URL ([WatchFeedVisualKind.canvas]).
  final String videoUrl;

  /// Video first frame / album cover / image.
  final String imageUrl;

  /// Lottie URL sent by the server (TrackPreview's waveform animation), only
  /// used to decide whether to show the waveform.
  final String animationUrl;

  /// Gradient colors (#RRGGBB / #AARRGGBB).
  final List<String> colors;

  const WatchFeedVisual({
    required this.kind,
    this.videoUrl = '',
    this.imageUrl = '',
    this.animationUrl = '',
    this.colors = const [],
  });
}

/// Item preview audio (a roughly 30-second chorus clip at a public CDN URL).
class WatchFeedAudio {
  final String url;
  final bool shouldLoop;

  /// Whether to fade in over 5 seconds (the official
  /// increase_volume_gradually).
  final bool fadeIn;

  const WatchFeedAudio({
    required this.url,
    this.shouldLoop = true,
    this.fadeIn = false,
  });
}

/// Artist row: avatar + name + follower count + follow.
class WatchFeedCreator {
  final String uri;
  final String name;
  final String subtitle;
  final String imageUrl;

  /// Monthly listeners (only in desktop entity feeds; spclient feeds use the
  /// follower count in [subtitle]).
  final int? monthlyListeners;

  /// Follow target (usually the same as [uri]); the follow button is hidden
  /// when empty.
  final String followUri;
  final String followText;
  final String followingText;

  const WatchFeedCreator({
    required this.uri,
    required this.name,
    this.subtitle = '',
    this.imageUrl = '',
    this.monthlyListeners,
    this.followUri = '',
    this.followText = '',
    this.followingText = '',
  });

  String get artistId => uri.split(':').last;
}

/// #tag: tapping opens that tag's discovery feed.
class WatchFeedHashtag {
  final String id;
  final String title;
  final String navigationUri;
  final String seedItemUri;

  const WatchFeedHashtag({
    required this.id,
    required this.title,
    required this.navigationUri,
    this.seedItemUri = '',
  });
}

/// Track row ("Play full song"): cover + title + artist + save button.
class WatchFeedEntityRow {
  final String title;
  final String subtitle;
  final String imageUrl;

  /// The uri played on tap (a track).
  final String playUri;

  final String accessibilityText;

  const WatchFeedEntityRow({
    required this.title,
    required this.playUri,
    this.subtitle = '',
    this.imageUrl = '',
    this.accessibilityText = '',
  });
}

/// One entry in the feed (one page of vertical-swipe cards).
class WatchFeedItem {
  /// Server item id (base64 of the track uri).
  final String id;

  /// The entity this item refers to (usually a track uri).
  final String uri;

  final WatchFeedVisual visual;
  final WatchFeedAudio? audio;
  final WatchFeedCreator? creator;
  final List<WatchFeedHashtag> hashtags;
  final WatchFeedEntityRow? entityRow;

  /// Extra text lines (titles of TextHeaderBody / StyledTextRow).
  final List<String> texts;

  /// Track info (from the track menu component), used for save / menu / play
  /// full song.
  final SpotifyTrack? track;

  /// Dark color extracted from the cover (ARGB, the desktop dialog
  /// background); when null the UI extracts it from the cover itself.
  final int? backgroundColor;

  /// Whether there is a share button / menu button / save button / progress
  /// bar (all decided by the server).
  final bool canShare;
  final bool hasMenu;
  final bool canSave;
  final bool hasProgressBar;

  const WatchFeedItem({
    required this.id,
    required this.uri,
    required this.visual,
    this.audio,
    this.creator,
    this.hashtags = const [],
    this.entityRow,
    this.texts = const [],
    this.track,
    this.backgroundColor,
    this.canShare = false,
    this.hasMenu = false,
    this.canSave = false,
    this.hasProgressBar = false,
  });

  /// The track used for save / play: prefers the full info from the menu
  /// component, otherwise builds a minimal track from the track row.
  SpotifyTrack? get playableTrack {
    if (track != null) return track;
    final row = entityRow;
    final uri = row?.playUri ?? this.uri;
    if (!uri.startsWith('spotify:track:')) return null;
    return SpotifyTrack(
      id: uri.split(':').last,
      uri: uri,
      name: row?.title ?? '',
      artists: [
        if (creator != null)
          SpotifyArtist(
            id: creator!.artistId,
            name: creator!.name,
            uri: creator!.uri,
          ),
      ],
      album: row == null || row.imageUrl.isEmpty
          ? null
          : SpotifyAlbum(
              id: '',
              name: '',
              images: [SpotifyImage(url: row.imageUrl)],
            ),
    );
  }
}

/// One page of an entity feed (Pathfinder watchFeedEntity, paged by offset).
class WatchFeedEntityPage {
  final List<WatchFeedItem> items;
  final int totalCount;

  /// Start of the next page; null means there is no more.
  final int? nextOffset;

  const WatchFeedEntityPage({
    this.items = const [],
    this.totalCount = 0,
    this.nextOffset,
  });
}

/// One page of the feed (with paging, related feeds and onboarding hints).
class WatchFeedPage {
  /// Rotating header titles (the i-th corresponds to the i-th horizontal
  /// feed), e.g. "Similar to X", "#folk".
  final List<String> headerTitles;

  final List<WatchFeedItem> items;

  /// Next page token (raw bytes); null means there is no more.
  final Uint8List? nextPageToken;

  /// Related feeds that can be switched left and right.
  final List<String> associatedFeedUris;

  /// Vertical-swipe hint text (e.g. "Swipe up to see more"); empty means the
  /// server did not send one.
  final String verticalOnboardingText;

  /// Horizontal-swipe hint text (e.g. "Swipe for more feeds").
  final String associatedOnboardingText;

  const WatchFeedPage({
    this.headerTitles = const [],
    this.items = const [],
    this.nextPageToken,
    this.associatedFeedUris = const [],
    this.verticalOnboardingText = '',
    this.associatedOnboardingText = '',
  });
}
