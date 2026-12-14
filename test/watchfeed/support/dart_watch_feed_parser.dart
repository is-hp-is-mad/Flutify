import 'dart:convert';
import 'dart:typed_data';

import 'package:flutify_app/models/album.dart';
import 'package:flutify_app/models/artist.dart';
import 'package:flutify_app/models/image.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/models/watch_feed.dart';
import 'package:flutify_app/services/watchfeed/watch_feed_decoder.dart';

import 'proto_tree.dart';

/// Watch Feed endpoint responses → in-memory model. Field numbers come from
/// decompiling Spotify Android 9.2.0.26 and from live testing; see
/// docs/DISCOVERY_FEED_ANALYSIS.md. Parsing is lenient throughout: unknown
/// components are skipped, missing fields get empty values, nothing throws.
/// [WatchFeedDecoder] for tests: turns fixtures (Protobuf / Pathfinder JSON)
/// into models for widget and service tests.
///
/// In production Rust does the parsing ([RustWatchFeedDecoder]), and its
/// correctness is covered with the same fixtures by
/// `rust/flutify_core/src/watchfeed_backend_tests.rs`; this is a copy of the
/// original Dart implementation.
class DartWatchFeedDecoder implements WatchFeedDecoder {
  const DartWatchFeedDecoder();

  @override
  Future<WatchFeedPage> feed(Uint8List bytes) async =>
      WatchFeedParser.parseFeed(bytes);

  @override
  Future<WatchFeedShelf?> browseShelf(Uint8List bytes) async =>
      WatchFeedParser.parseBrowseShelf(bytes);

  @override
  Future<WatchFeedShelf?> seedShelf(Uint8List bytes) async =>
      WatchFeedParser.parseSeedShelf(bytes);

  @override
  Future<WatchFeedEntityPage> entityFeed(Map<String, dynamic> data) async =>
      WatchFeedParser.parseEntityFeed(data);

  @override
  Future<WatchFeedPage> discoveryFeedView(
    Map<String, dynamic> data, {
    List<String> previousItems = const [],
  }) async => WatchFeedParser.parseDiscoveryFeedView(
    data,
    previousItems: previousItems,
  );
}

abstract final class WatchFeedParser {
  // ---------------------------------------------------------------------------
  // Entry point: search page Browse
  // ---------------------------------------------------------------------------

  /// `browsita/v1/browse` → the first WatchFeed section (`Discover something
  /// new`); null if there is none.
  ///
  /// ResolvedBrowse{1 BrowseStructure{1 repeated Section}},
  /// Section{4 WatchFeed{1 Heading, 2 repeated WatchFeedItem{2 DecoratedEntrypointMetadata}}}.
  static WatchFeedShelf? parseBrowseShelf(List<int> bytes) {
    final sections = ProtoMsg.parse(bytes).msg(1).msgs(1);
    for (final section in sections) {
      if (!section.has(4)) continue;
      final watchFeed = section.msg(4);
      final entries = [
        for (final item in watchFeed.msgs(2)) ?_decoratedEntry(item.msg(2)),
      ];
      if (entries.isEmpty) continue;
      return WatchFeedShelf(
        title: _firstString(watchFeed.msg(1)),
        entries: entries,
      );
    }
    return null;
  }

  /// DecoratedEntrypointMetadata{1 uri, 2 first_item_uri, 3 overline, 4 title, 5 subtitle,
  /// 6 thumbnail{1 url}, 7 video_file{1 url}, 8 navigation_uri, 9 accessibility, 10 cover{1 url}}.
  static WatchFeedEntry? _decoratedEntry(ProtoMsg m) {
    final navigation = m.str(8).isNotEmpty ? m.str(8) : m.str(1);
    if (!navigation.startsWith('spotify:watch-feed')) return null;
    return WatchFeedEntry(
      title: m.str(4),
      subtitle: m.str(5),
      overline: m.str(3),
      feedUri: navigation,
      firstItemUri: m.str(2),
      thumbnailUrl: m.msg(6).str(1),
      videoUrl: _httpUrl(m.msg(7).str(1)),
      coverUrl: m.msg(10).str(1),
      accessibilityText: m.str(9),
    );
  }

  // ---------------------------------------------------------------------------
  // Entry point: seeded by a track (`Explore <artist>`)
  // ---------------------------------------------------------------------------

  /// `discovery-from-seed` → DiscoveryFromSeedResponse{1 Any WatchFeedVideoCarouselComponent
  /// {1 title, 2 repeated Any WatchFeedVideoCardComponent}}; null when empty.
  static WatchFeedShelf? parseSeedShelf(List<int> bytes) {
    final carousel = ProtoMsg.parse(bytes).any(1);
    if (carousel == null ||
        carousel.typeName != 'WatchFeedVideoCarouselComponent') {
      return null;
    }
    final entries = <WatchFeedEntry>[];
    for (final card in carousel.value.anys(2)) {
      if (card.typeName != 'WatchFeedVideoCardComponent') continue;
      // {1 title, 2 subtitle, 3 thumbnail_image_url, 4 navigate_uri, 8 entity_uri,
      //  9 video_file{1 uri}, 10 accessibility_text, 11 overline}
      final m = card.value;
      if (!m.str(4).startsWith('spotify:watch-feed')) continue;
      entries.add(
        WatchFeedEntry(
          title: m.str(1),
          subtitle: m.str(2),
          overline: m.str(11),
          feedUri: m.str(4),
          thumbnailUrl: m.str(3),
          videoUrl: _httpUrl(m.msg(9).str(1)),
          accessibilityText: m.str(10),
        ),
      );
    }
    if (entries.isEmpty) return null;
    return WatchFeedShelf(title: carousel.value.str(1), entries: entries);
  }

  // ---------------------------------------------------------------------------
  // The feed itself
  // ---------------------------------------------------------------------------

  /// `watch-feed-view/v1/feed` → WatchFeedResponse{1 Any header, 2 repeated Any items,
  /// 3 Any onboarding, 99 pivoting{1 repeated uri}, 100 pagination{2 next_page_token}}.
  static WatchFeedPage parseFeed(List<int> bytes) {
    final response = ProtoMsg.parse(bytes);
    final items = <WatchFeedItem>[
      for (final layout in response.anys(2)) ?_item(layout),
    ];
    final onboarding = response.any(3);
    var vertical = '';
    var associated = '';
    if (onboarding != null && onboarding.typeName == 'OnboardingComponentV2') {
      // {1 Any main(VerticalOnboarding{1 title}), 2 Any associated(AssociatedFeedsOnboarding{1 title})}
      vertical = onboarding.value.any(1)?.value.str(1) ?? '';
      associated = onboarding.value.any(2)?.value.str(1) ?? '';
    } else if (onboarding?.typeName == 'VerticalOnboardingComponent') {
      vertical = onboarding!.value.str(1);
    }
    final next = response.msg(100).bytes(2);
    return WatchFeedPage(
      headerTitles: _headerTitles(response.any(1)),
      items: items,
      nextPageToken: next == null || next.isEmpty ? null : next,
      associatedFeedUris: response
          .msg(99)
          .strs(1)
          .where((u) => u.startsWith('spotify:watch-feed'))
          .toList(),
      verticalOnboardingText: vertical,
      associatedOnboardingText: associated,
    );
  }

  /// FeedHeaderComponent{2 title, 6 Any body}; when body is
  /// PivotingHeaderBody{1 repeated Any bodies}, each body's title maps to one
  /// horizontal feed.
  static List<String> _headerTitles(ProtoAny? header) {
    if (header == null) return const [];
    final m = header.value;
    final body = m.any(6);
    if (body != null && body.typeName == 'PivotingHeaderBodyComponent') {
      return [
        for (final b in body.value.anys(1))
          if (_bodyTitle(b) case final t when t.isNotEmpty) t,
      ];
    }
    final single = body == null ? '' : _bodyTitle(body);
    if (single.isNotEmpty) return [single];
    return [if (m.str(2).isNotEmpty) m.str(2)];
  }

  /// Title of a header body: TextHeaderBody{2 title} /
  /// NavigationHeaderBody{1 title} / AnimationHeaderBody{2 subtitle}.
  static String _bodyTitle(ProtoAny body) => switch (body.typeName) {
    'TextHeaderBodyComponent' => body.value.str(2),
    'NavigationHeaderBodyComponent' => body.value.str(1),
    'AnimationHeaderBodyComponent' => body.value.str(2),
    _ => '',
  };

  /// One layout → item; only TwoColumns / StorytellingDefault are recognized,
  /// others (survey pages, tag-cloud end pages, etc.) are skipped.
  static WatchFeedItem? _item(ProtoAny layout) {
    final m = layout.value;
    final ProtoAny? content;
    final List<ProtoAny> overlays;
    final String id;
    final String uri;
    switch (layout.typeName) {
      case 'WatchFeedTwoColumnsLayout':
        // {1 item_id, 2 content, 3 top, 4 main, 5 action, 6 bottom, 8 uri, 11 separated_bottom}
        content = m.any(2);
        overlays = [
          ...m.anys(3),
          ...m.anys(4),
          ...m.anys(5),
          ...m.anys(6),
          ...m.anys(11),
        ];
        id = m.str(1);
        uri = m.str(8);
      case 'StorytellingDefaultLayout':
        // {1 content, 2 top, 3 center, 4 bottom, 5 item_id, 8 uri}
        content = m.any(1);
        overlays = [...m.anys(2), ...m.anys(3), ...m.anys(4)];
        id = m.str(5);
        uri = m.str(8);
      default:
        return null;
    }
    final parsedContent = content == null ? null : _content(content);
    if (parsedContent == null) return null;

    WatchFeedCreator? creator;
    WatchFeedEntityRow? entityRow;
    SpotifyTrack? track;
    final hashtags = <WatchFeedHashtag>[];
    final texts = <String>[];
    var canShare = false;
    var hasMenu = false;
    var canSave = false;
    var hasProgressBar = false;
    for (final overlay in overlays) {
      final o = overlay.value;
      switch (overlay.typeName) {
        case 'CreatorRowComponent':
          creator ??= _creator(o);
        case 'HashtagRowComponent':
          // {1 repeated Any<Hashtag>}: the official client does not check the inner
          // type_url, and neither do we.
          for (final h in o.anys(1)) {
            if (_hashtag(h.value) case final tag?) hashtags.add(tag);
          }
        case 'HashtagCloudComponent':
          for (final h in o.msgs(2)) {
            if (_hashtag(h) case final tag?) hashtags.add(tag);
          }
        case 'BoxedEntityRowComponentV2':
          entityRow ??= _entityRow(o);
          if (o.any(8)?.typeName.contains('AddToCollection') ?? false) {
            canSave = true;
          }
        case 'TrackContextMenuButtonComponent':
          hasMenu = true;
          track ??= _menuTrack(o);
        case 'EntityShareButtonComponent' || 'LabeledShareButtonComponent':
          canShare = true;
        case 'AddToCollectionButtonComponent' ||
            'LabeledAddToCollectionButtonComponent':
          canSave = true;
        case 'ProgressBarComponent':
          hasProgressBar = true;
        case 'TextHeaderBodyComponent':
          if (o.str(2).isNotEmpty) texts.add(o.str(2));
        case 'StyledTextRowComponent':
          if (o.str(1).isNotEmpty) texts.add(o.str(1));
      }
    }
    final (visual, audio, contentUri) = parsedContent;
    return WatchFeedItem(
      id: id,
      uri: uri.isNotEmpty ? uri : contentUri,
      visual: visual,
      audio: audio,
      creator: creator,
      hashtags: hashtags,
      entityRow: entityRow,
      texts: texts,
      track: track,
      canShare: canShare,
      hasMenu: hasMenu,
      canSave: canSave,
      hasProgressBar: hasProgressBar,
    );
  }

  /// Visual + preview + content entity uri; unsupported content types return
  /// null (the whole item is skipped).
  static (WatchFeedVisual, WatchFeedAudio?, String)? _content(
    ProtoAny content,
  ) {
    final m = content.value;
    switch (content.typeName) {
      case 'CanvasContent':
        // {1 track_uri, 2 video_file{1 uri}, 3 audio_file, 4 thumbnail{1 url}, 5 should_loop, 7 increase_volume_gradually}
        final video = _httpUrl(m.msg(2).str(1));
        return (
          WatchFeedVisual(
            kind: video.isEmpty
                ? WatchFeedVisualKind.image
                : WatchFeedVisualKind.canvas,
            videoUrl: video,
            imageUrl: m.msg(4).str(1),
          ),
          _audio(m.msg(3), loop: m.flag(5), fadeIn: m.flag(7)),
          m.str(1),
        );
      case 'TrackPreviewContent':
        // {1 entity_uri, 2 audio_file, 3 thumbnail{1 url}, 4 animation_url, 5 should_loop, 7 increase_volume_gradually}
        return (
          WatchFeedVisual(
            kind: WatchFeedVisualKind.trackPreview,
            imageUrl: m.msg(3).str(1),
            animationUrl: m.str(4),
          ),
          _audio(m.msg(2), loop: m.flag(5), fadeIn: m.flag(7)),
          m.str(1),
        );
      case 'VideoContent':
        // {1 video_uri, 2 video_file{1 uri, 2 type}, 3 thumbnail}; only direct links
        // (type URL=0) are supported.
        final file = m.msg(2);
        final video = file.integer(2) == 0 ? _httpUrl(file.str(1)) : '';
        return (
          WatchFeedVisual(
            kind: video.isEmpty
                ? WatchFeedVisualKind.image
                : WatchFeedVisualKind.canvas,
            videoUrl: video,
            imageUrl: m.msg(3).str(1),
          ),
          null,
          m.str(1),
        );
      case 'ImageContent':
        // {1 image{1 url}, 2 background_audio_preview{1 audio_file, 2 should_loop, 3 entity_uri}, 3 increase}
        final bg = m.msg(2);
        return (
          WatchFeedVisual(
            kind: WatchFeedVisualKind.image,
            imageUrl: m.msg(1).str(1),
          ),
          _audio(bg.msg(1), loop: bg.flag(2), fadeIn: m.flag(3)),
          bg.str(3),
        );
      case 'LinearGradientContent' || 'LottieAnimationContent':
        // Gradient{1 repeated colors, 2 bg audio, 3 increase}; Lottie{1 url, 2 bg
        // audio, 3 increase} is drawn as the default gradient.
        final bg = m.msg(2);
        return (
          WatchFeedVisual(
            kind: WatchFeedVisualKind.gradient,
            colors: content.typeName == 'LinearGradientContent'
                ? m.strs(1)
                : const [],
          ),
          _audio(bg.msg(1), loop: bg.flag(2), fadeIn: m.flag(3)),
          bg.str(3),
        );
      default:
        return null;
    }
  }

  /// AudioFile{1 cdn_url, 2 file_id}: full URL = cdn_url + file_id.
  static WatchFeedAudio? _audio(
    ProtoMsg file, {
    required bool loop,
    required bool fadeIn,
  }) {
    final url = _httpUrl('${file.str(1)}${file.str(2)}');
    if (url.isEmpty) return null;
    return WatchFeedAudio(url: url, shouldLoop: loop, fadeIn: fadeIn);
  }

  /// CreatorRow{1 repeated creator_uris, 2 repeated Visual{1 Artwork{1 uri}}, 3 title, 4 subtitle,
  /// 5 FollowAction{1 follow_uri, 2 follow_text, 3 following_text}}.
  static WatchFeedCreator? _creator(ProtoMsg m) {
    final uris = m.strs(1);
    final name = m.str(3);
    if (name.isEmpty) return null;
    final visuals = m.msgs(2);
    final follow = m.msg(5);
    return WatchFeedCreator(
      uri: uris.isEmpty ? '' : uris.first,
      name: name,
      subtitle: m.str(4),
      imageUrl: visuals.isEmpty ? '' : visuals.first.msg(1).str(1),
      followUri: follow.str(1),
      followText: follow.str(2),
      followingText: follow.str(3),
    );
  }

  /// Hashtag{1 id, 2 title, 3 seed_item_uri, 4 navigation_uri}.
  static WatchFeedHashtag? _hashtag(ProtoMsg m) {
    final title = m.str(2);
    final navigation = m.str(4);
    if (title.isEmpty || !navigation.startsWith('spotify:watch-feed')) {
      return null;
    }
    return WatchFeedHashtag(
      id: m.str(1),
      title: title,
      navigationUri: navigation,
      seedItemUri: m.str(3),
    );
  }

  /// BoxedEntityRowV2{1 title, 2 subtitle, 3 image{1 url}, 6 tap_action{1 navigation{1 uri} | 2 play{1 uri}}, 7 a11y}.
  static WatchFeedEntityRow? _entityRow(ProtoMsg m) {
    final tap = m.msg(6);
    final play = tap.msg(2).str(1).isNotEmpty
        ? tap.msg(2).str(1)
        : tap.msg(1).str(1);
    if (m.str(1).isEmpty || play.isEmpty) return null;
    return WatchFeedEntityRow(
      title: m.str(1),
      subtitle: m.str(2),
      imageUrl: m.msg(3).str(1),
      playUri: play,
      accessibilityText: m.str(7),
    );
  }

  /// TrackContextMenuButton{1 Track{1 uri, 2 name}, 2 Album{1 uri, 2 name, 3 image{1 url}},
  /// 3 repeated Artist{1 uri, 2 name}} → a minimal usable track.
  static SpotifyTrack? _menuTrack(ProtoMsg m) {
    final t = m.msg(1);
    final uri = t.str(1);
    if (!uri.startsWith('spotify:track:')) return null;
    final album = m.msg(2);
    final cover = album.msg(3).str(1);
    return SpotifyTrack(
      id: _id(uri),
      uri: uri,
      name: t.str(2),
      artists: [
        for (final a in m.msgs(3))
          if (a.str(1).isNotEmpty)
            SpotifyArtist(id: _id(a.str(1)), name: a.str(2), uri: a.str(1)),
      ],
      album: album.str(1).isEmpty
          ? null
          : SpotifyAlbum(
              id: _id(album.str(1)),
              name: album.str(2),
              uri: album.str(1),
              images: [if (cover.isNotEmpty) SpotifyImage(url: cover)],
            ),
    );
  }

  // ---------------------------------------------------------------------------
  // Entity feed (desktop: Pathfinder watchFeedEntity, JSON)
  // ---------------------------------------------------------------------------

  /// `data.getWatchFeedForEntity{items[TrackResponseWrapper{data: Track}], totalCount,
  /// pagingInfo{nextOffset}}` → items. From each Track: canvas (play the video
  /// if present), previews.audioPreviews (preview audio), discoveryFeedHashtags
  /// (#tags, titles without the #), albumOfTrack.coverArt.extractedColors
  /// .colorDark (background color).
  static WatchFeedEntityPage parseEntityFeed(Map<String, dynamic> data) {
    final feed = _map(data['getWatchFeedForEntity']);
    final items = <WatchFeedItem>[];
    for (final wrapper in _list(feed['items'])) {
      final track = _map(_map(wrapper)['data']);
      if (track['__typename'] != 'Track') continue;
      final item = _entityTrack(track);
      if (item != null) items.add(item);
    }
    final next = _map(feed['pagingInfo'])['nextOffset'];
    return WatchFeedEntityPage(
      items: items,
      totalCount: (feed['totalCount'] as num?)?.toInt() ?? items.length,
      nextOffset: next is num ? next.toInt() : null,
    );
  }

  /// open.spotify.com web `watchFeedView` (the #tag discovery feed, see
  /// dwp-watch-feed-view-container) → [WatchFeedPage].
  static WatchFeedPage parseDiscoveryFeedView(
    Map<String, dynamic> data, {
    List<String> previousItems = const [],
  }) {
    final home = _map(data['homeSections']);
    final items = <WatchFeedItem>[];
    var title = '';
    int? nextOffset;
    for (final rawSection in _list(home['sections'])) {
      final section = _map(rawSection);
      if (section['__typename'] != 'HomeSection') continue;
      final sectionData = _map(section['data']);
      final typename = _str(sectionData['__typename']);
      if (typename != 'HomeWatchFeedSectionData' &&
          typename != 'HomeGenericSectionData') {
        continue;
      }
      final label = _str(_map(sectionData['title'])['transformedLabel']);
      if (label.isNotEmpty) title = label;
      final sectionItems = _map(section['sectionItems']);
      for (final rawItem in _list(sectionItems['items'])) {
        final content = _map(_map(rawItem)['content']);
        if (content['__typename'] != 'TrackResponseWrapper') continue;
        final track = _map(content['data']);
        if (track['__typename'] != 'Track') continue;
        final parsed = _entityTrack(track);
        if (parsed != null) items.add(parsed);
      }
      final next = _map(sectionItems['pagingInfo'])['nextOffset'];
      if (next is num && next.toInt() > 0) nextOffset = next.toInt();
    }
    final nextToken = nextOffset == null
        ? null
        : Uint8List.fromList(
            utf8.encode(
              'web:${jsonEncode({
                'offset': nextOffset,
                'previousItems': [...previousItems, ...items.map((i) => i.uri)],
              })}',
            ),
          );
    return WatchFeedPage(
      headerTitles: [if (title.isNotEmpty) title],
      items: items,
      nextPageToken: nextToken,
    );
  }

  static WatchFeedItem? _entityTrack(Map<String, dynamic> t) {
    final uri = _str(t['uri']);
    if (!uri.startsWith('spotify:track:')) return null;
    final album = _map(t['albumOfTrack']);
    final coverArt = _map(album['coverArt']);
    final cover = _largest(_list(coverArt['sources']));
    final artists = [
      for (final a in _list(_map(t['artists'])['items'])) _map(a),
    ];
    final first = artists.isEmpty ? const <String, dynamic>{} : artists.first;
    final canvas = _map(t['canvas']);
    final canvasUrl = _httpUrl(_str(canvas['url']));
    final canvasThumb = _largest(_list(_map(canvas['thumbnail'])['sources']));
    final preview = _list(_map(_map(t['previews'])['audioPreviews'])['items']);
    final previewUrl = preview.isEmpty
        ? ''
        : _httpUrl(_str(_map(preview.first)['url']));
    final dark = _map(_map(coverArt['extractedColors'])['colorDark']);
    final darkHex = dark['isFallback'] == true ? '' : _str(dark['hex']);
    final firstUri = _str(first['uri']);
    final track = SpotifyTrack(
      id: _id(uri),
      uri: uri,
      name: _str(t['name']),
      explicit: _str(_map(t['contentRating'])['label']) == 'EXPLICIT',
      artists: [
        for (final a in artists)
          if (_str(a['uri']).isNotEmpty)
            SpotifyArtist(
              id: _id(_str(a['uri'])),
              uri: _str(a['uri']),
              name: _str(_map(a['profile'])['name']),
            ),
      ],
      album: _str(album['uri']).isEmpty
          ? null
          : SpotifyAlbum(
              id: _id(_str(album['uri'])),
              uri: _str(album['uri']),
              name: _str(album['name']),
              images: [if (cover.isNotEmpty) SpotifyImage(url: cover)],
            ),
    );
    final listeners = _map(first['stats'])['monthlyListeners'];
    return WatchFeedItem(
      id: uri,
      uri: uri,
      visual: canvasUrl.isNotEmpty
          ? WatchFeedVisual(
              kind: WatchFeedVisualKind.canvas,
              videoUrl: canvasUrl,
              imageUrl: canvasThumb.isNotEmpty ? canvasThumb : cover,
            )
          : WatchFeedVisual(
              kind: WatchFeedVisualKind.trackPreview,
              imageUrl: cover,
            ),
      audio: previewUrl.isEmpty
          ? null
          : WatchFeedAudio(url: previewUrl, shouldLoop: true),
      creator: firstUri.isEmpty
          ? null
          : WatchFeedCreator(
              uri: firstUri,
              name: _str(_map(first['profile'])['name']),
              imageUrl: _largest(
                _list(_map(_map(first['visuals'])['avatarImage'])['sources']),
                smallest: true,
              ),
              monthlyListeners: listeners is num ? listeners.toInt() : null,
              followUri: firstUri,
            ),
      hashtags: [
        for (final h in _list(t['discoveryFeedHashtags']))
          if (_str(_map(h)['title']).isNotEmpty &&
              _str(_map(h)['uri']).startsWith('spotify:watch-feed'))
            WatchFeedHashtag(
              id: _id(_str(_map(h)['uri']).split('?').first),
              title: '#${_str(_map(h)['title'])}',
              navigationUri: _str(_map(h)['uri']),
              seedItemUri: uri,
            ),
      ],
      track: track,
      backgroundColor: _hexColor(darkHex),
      canShare: true,
      hasMenu: true,
      canSave: true,
      hasProgressBar: true,
    );
  }

  static Map<String, dynamic> _map(Object? v) =>
      v is Map<String, dynamic> ? v : const <String, dynamic>{};

  static List<Object?> _list(Object? v) => v is List ? v : const [];

  static String _str(Object? v) => v is String ? v : '';

  /// The largest image among the sources (or the smallest with [smallest]).
  static String _largest(List<Object?> sources, {bool smallest = false}) {
    String best = '';
    num bestSize = smallest ? double.infinity : -1;
    for (final s in sources) {
      final m = _map(s);
      final url = _str(m['url']);
      if (url.isEmpty) continue;
      final size = (m['width'] ?? m['maxWidth'] ?? 0) as num;
      if (smallest ? size < bestSize : size > bestSize) {
        best = url;
        bestSize = size;
      }
    }
    return best;
  }

  /// `#RRGGBB` → opaque ARGB; null if the format is wrong.
  static int? _hexColor(String hex) {
    final v = hex.startsWith('#') ? hex.substring(1) : hex;
    if (v.length != 6) return null;
    final rgb = int.tryParse(v, radix: 16);
    return rgb == null ? null : 0xFF000000 | rgb;
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  static String _id(String uri) => uri.split(':').last;

  /// Accepts https URLs only; fields such as VideoFile are sometimes a manifest
  /// id.
  static String _httpUrl(String value) =>
      value.startsWith('https://') ? value : '';

  /// The first non-empty string in a nested message (Heading is several levels
  /// of oneof; only the title text matters).
  static String _firstString(ProtoMsg m, [int depth = 0]) {
    for (var field = 1; field <= 4; field++) {
      final s = m.str(field);
      if (s.isNotEmpty && !s.codeUnits.any((c) => c < 0x20)) return s;
      if (depth < 3) {
        final nested = _firstString(m.msg(field), depth + 1);
        if (nested.isNotEmpty) return nested;
      }
    }
    return '';
  }
}
