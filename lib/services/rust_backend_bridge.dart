import '../core/rust_core.dart';
import '../l10n/app_locale.dart';
import '../models/album.dart';
import '../models/artist.dart';
import '../models/image.dart';
import '../models/playlist.dart';
import '../models/track.dart';
import '../models/track_credits.dart';
import '../models/watch_feed.dart';
import '../src/rust/api/backend.dart' as rust;
import '../src/rust/api/watchfeed.dart' as wf;
import 'library/collection_codec.dart';
import 'library/playlist_cover.dart';
import 'lyrics/lrclib_candidate.dart';
import 'lyrics/lrclib_client.dart';
import 'network/rust_route.dart';
import 'storage/auth_session_store.dart';

/// Bridge for session sync and DTO conversion between Dart and the
/// `flutify_core` Rust backend.
class RustBackendBridge {
  RustBackendBridge._();

  /// Returns the proxy address for Rust requests (`''` for direct); returns
  /// null when the gateway config is invalid (handed to Dart, which reports
  /// the invalid config).
  ///
  /// Addresses that need the self-hosted gateway also go to Rust: first make
  /// sure Rust has the latest gateway config; Rust's unified egress then
  /// rewrites them to the gateway, adds the gateway credentials and sends them
  /// through the gateway host's proxy (the return value is then the gateway
  /// host's proxy).
  static Future<String?> proxyForUrl(String url) async {
    final route = await rustRouteFor(Uri.parse(url));
    if (route == null) return null;
    try {
      await pushRustNetConfigIfChanged();
    } on StateError {
      return null;
    }
    return route.proxy;
  }

  static void syncSession(AuthSessionStore auth, {String? deviceId}) {
    if (!RustCore.ready) return;
    syncLanguage();
    // The Rust session is a Web session: it mints tokens from sp_dc and sends
    // web player headers. Desktop sessions send their requests from Dart.
    if (auth.isDesktopSession) {
      rust.rustSessionClear();
      return;
    }
    rust.rustSessionConfigure(
      config: rust.RustSessionConfig(
        spDc: auth.spDc,
        accessToken: auth.accessToken,
        accessTokenExpiryMs: auth.accessTokenExpiry,
        clientToken: auth.clientToken,
        clientTokenExpiryMs: auth.clientTokenExpiry,
        deviceId: deviceId ?? auth.deviceId,
        proxy: '',
        epoch: BigInt.from(auth.sessionEpoch),
      ),
    );
  }

  static void clearSession() {
    if (!RustCore.ready) return;
    rust.rustSessionClear();
  }

  /// Syncs the UI language ([AppLocale.spotifyLanguage]) to Rust: Pathfinder /
  /// spclient requests sent by Rust carry Accept-Language from it, so
  /// server-side text like home section titles and radio names follows the UI
  /// language.
  static void syncLanguage() {
    if (!RustCore.ready) return;
    rust.rustSetAcceptLanguage(language: AppLocale.spotifyLanguage);
  }

  static SpotifyImage imageFromDto(rust.RustImageDto dto) =>
      SpotifyImage(url: dto.url, width: dto.width, height: dto.height);

  static SpotifyArtist artistFromDto(rust.RustArtistDto dto) => SpotifyArtist(
    id: dto.id,
    name: dto.name,
    uri: dto.uri,
    images: [for (final img in dto.images) imageFromDto(img)],
    followers: dto.followers?.toInt(),
  );

  static SpotifyAlbum albumFromDto(rust.RustAlbumDto dto) => SpotifyAlbum(
    id: dto.id,
    name: dto.name,
    uri: dto.uri,
    albumType: dto.albumType,
    releaseDate: dto.releaseDate,
    totalTracks: dto.totalTracks,
    images: [for (final img in dto.images) imageFromDto(img)],
    artists: [for (final a in dto.artists) artistFromDto(a)],
  );

  static SpotifyTrack trackFromDto(rust.RustTrackDto dto) => SpotifyTrack(
    id: dto.id,
    name: dto.name,
    uri: dto.uri,
    artists: [for (final a in dto.artists) artistFromDto(a)],
    album: dto.album == null ? null : albumFromDto(dto.album!),
    durationMs: dto.durationMs,
    explicit: dto.explicit,
    isPlayable: dto.isPlayable,
    addedAt: dto.addedAtMs == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(dto.addedAtMs!.toInt()),
  );

  static SpotifyPlaylist playlistFromDto(rust.RustPlaylistDto dto) {
    final tracks = [for (final t in dto.tracks) trackFromDto(t)];
    final baseImages = [for (final img in dto.images) imageFromDto(img)];
    final images = baseImages.isNotEmpty
        ? baseImages
        : PlaylistCover.fromAlbumCovers(
            tracks
                .take(12)
                .map((t) => t.album?.images ?? const <SpotifyImage>[]),
          );
    return SpotifyPlaylist(
      id: dto.id,
      name: dto.name,
      uri: dto.uri,
      description: dto.description,
      ownerName: dto.ownerName,
      images: images,
      totalTracks: dto.totalTracks,
      tracks: tracks,
    );
  }

  static CollectionEntry collectionEntryFromDto(
    rust.RustCollectionEntryDto dto,
  ) => CollectionEntry(uri: dto.uri, addedAt: dto.addedAtSec.toInt());

  static SpotifyPlaylist playlistSummaryFromDto(
    rust.RustPlaylistSummaryDto dto,
  ) => SpotifyPlaylist(
    id: dto.id,
    name: dto.name,
    uri: dto.uri,
    description: dto.description,
    ownerName: dto.ownerName,
    images: [for (final img in dto.images) imageFromDto(img)],
    totalTracks: dto.totalTracks,
  );

  static TrackCredits trackCreditsFromDto(rust.RustTrackCreditsDto dto) =>
      TrackCredits(
        trackName: dto.trackName,
        groups: [
          for (final g in dto.groups)
            CreditGroup(
              name: g.name,
              people: [
                for (final p in g.people)
                  CreditPerson(
                    name: p.name,
                    roles: List.unmodifiable(p.roles),
                    artistId: p.artistId,
                  ),
              ],
            ),
        ],
        sources: List.unmodifiable(dto.sources),
      );

  static WatchFeedEntry watchFeedEntryFromDto(rust.RustWatchFeedEntryDto dto) =>
      WatchFeedEntry(
        title: dto.title,
        subtitle: dto.subtitle,
        overline: dto.overline,
        feedUri: dto.feedUri,
        firstItemUri: dto.firstItemUri,
        thumbnailUrl: dto.thumbnailUrl,
        videoUrl: dto.videoUrl,
        coverUrl: dto.coverUrl,
        accessibilityText: dto.accessibilityText,
      );

  static WatchFeedShelf watchFeedShelfFromDto(rust.RustWatchFeedShelfDto dto) =>
      WatchFeedShelf(
        title: dto.title,
        entries: [for (final e in dto.entries) watchFeedEntryFromDto(e)],
      );

  static WatchFeedVisualKind _visualKind(int kind) => switch (kind) {
    0 => WatchFeedVisualKind.canvas,
    1 => WatchFeedVisualKind.trackPreview,
    2 => WatchFeedVisualKind.image,
    _ => WatchFeedVisualKind.gradient,
  };

  static WatchFeedItem watchFeedItemFromDto(rust.RustWatchFeedItemDto dto) =>
      WatchFeedItem(
        id: dto.id,
        uri: dto.uri,
        visual: WatchFeedVisual(
          kind: _visualKind(dto.visual.kind),
          videoUrl: dto.visual.videoUrl,
          imageUrl: dto.visual.imageUrl,
          animationUrl: dto.visual.animationUrl,
          colors: dto.visual.colors,
        ),
        audio: dto.audio == null
            ? null
            : WatchFeedAudio(
                url: dto.audio!.url,
                shouldLoop: dto.audio!.shouldLoop,
                fadeIn: dto.audio!.fadeIn,
              ),
        creator: dto.creator == null
            ? null
            : WatchFeedCreator(
                uri: dto.creator!.uri,
                name: dto.creator!.name,
                subtitle: dto.creator!.subtitle,
                imageUrl: dto.creator!.imageUrl,
                monthlyListeners: dto.creator!.monthlyListeners?.toInt(),
                followUri: dto.creator!.followUri,
                followText: dto.creator!.followText,
                followingText: dto.creator!.followingText,
              ),
        hashtags: [
          for (final h in dto.hashtags)
            WatchFeedHashtag(
              id: h.id,
              title: h.title,
              navigationUri: h.navigationUri,
              seedItemUri: h.seedItemUri,
            ),
        ],
        entityRow: dto.entityRow == null
            ? null
            : WatchFeedEntityRow(
                title: dto.entityRow!.title,
                subtitle: dto.entityRow!.subtitle,
                imageUrl: dto.entityRow!.imageUrl,
                playUri: dto.entityRow!.playUri,
                accessibilityText: dto.entityRow!.accessibilityText,
              ),
        texts: dto.texts,
        track: dto.track == null ? null : trackFromDto(dto.track!),
        backgroundColor: dto.backgroundColor?.toInt(),
        canShare: dto.canShare,
        hasMenu: dto.hasMenu,
        canSave: dto.canSave,
        hasProgressBar: dto.hasProgressBar,
      );

  static WatchFeedPage watchFeedPageFromDto(rust.RustWatchFeedPageDto dto) =>
      WatchFeedPage(
        headerTitles: dto.headerTitles,
        items: [for (final item in dto.items) watchFeedItemFromDto(item)],
        nextPageToken: dto.nextPageToken,
        associatedFeedUris: dto.associatedFeedUris,
        verticalOnboardingText: dto.verticalOnboardingText,
        associatedOnboardingText: dto.associatedOnboardingText,
      );

  static WatchFeedEntityPage watchFeedEntityPageFromDto(
    wf.RustWatchFeedEntityPageDto dto,
  ) => WatchFeedEntityPage(
    items: [for (final item in dto.items) watchFeedItemFromDto(item)],
    totalCount: dto.totalCount.toInt(),
    nextOffset: dto.nextOffset?.toInt(),
  );

  static LrclibResponse lrclibResponseFromDto(rust.RustLrclibResponseDto dto) =>
      LrclibResponse([
        for (final c in dto.candidates)
          if (c.syncedLyrics.isNotEmpty || c.instrumental)
            LrclibCandidate(
              trackName: c.trackName,
              artistName: c.artistName,
              albumName: c.albumName,
              synced: c.syncedLyrics,
              duration: c.durationSec,
              instrumental: c.instrumental,
            ),
      ], networkError: dto.networkError);
}
