import 'dart:async';

import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/models/album.dart';
import 'package:flutify_app/models/app_preferences.dart';
import 'package:flutify_app/models/artist.dart';
import 'package:flutify_app/models/playback_context.dart';
import 'package:flutify_app/models/playlist.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/spotify_api_service.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/navigation/app_routes.dart';
import 'package:flutify_app/ui/screens/detail/widgets/collection_widgets.dart';
import 'package:flutify_app/ui/screens/main_shell.dart';
import 'package:flutify_app/ui/widgets/cover_image.dart';
import 'package:flutify_app/ui/widgets/track_table/track_table_header.dart';
import 'package:flutify_app/ui/widgets/track_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';

/// Playlist page table (synthetic data only): list header / album and date
/// added columns, sorting by tapping column names, in-playlist search,
/// compact view.
void main() {
  final zh = lookupAppLocalizations(const Locale('zh'));

  SpotifyTrack track(String name, String album, {int? daysAgo}) => SpotifyTrack(
    id: 'synthetic-$name',
    name: name,
    artists: [SpotifyArtist(id: 'a-$name', name: 'Artist $name')],
    album: SpotifyAlbum(id: 'al-$album', name: album),
    durationMs: 180000,
    addedAt: daysAgo == null
        ? null
        : DateTime.now().subtract(Duration(days: daysAgo)),
  );

  final playlist = SpotifyPlaylist(
    id: 'synthetic-table-playlist',
    name: 'Synthetic Table Playlist',
    ownerName: 'Tester',
    tracks: [
      track('Charlie', 'Album Three', daysAgo: 3),
      track('Alpha', 'Album One', daysAgo: 400),
      track('Bravo', 'Album Two'),
    ],
    totalTracks: 3,
  );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(
    WidgetTester tester,
    Size size, {
    Map<String, Object> initialValues = const {},
    SpotifyPlaylist? target,
    SpotifyApiService Function(StorageService storage)? api,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    ArtworkPalette.enabled = false;
    SharedPreferences.setMockInitialValues(initialValues);
    final storage = await StorageService.init();
    await tester.pumpWidget(
      FlutifyApp(
        storageService: storage,
        audioEngine: FakeAudioPlayerService(),
        emePlayer: EmePlayer(),
        spotifyApiService:
            api?.call(storage) ?? SpotifyApiService(storage.auth),
      ),
    );
    await settle(tester);
    AppRoutes.openPlaylist(
      tester.element(find.byType(MainShell)),
      target ?? playlist,
    );
    await settle(tester);
  }

  AppPreferences prefsOf(WidgetTester tester) =>
      tester.element(find.byType(MainShell)).read<PreferencesProvider>().prefs;

  /// Track names currently shown (top to bottom).
  List<String> rows(WidgetTester tester) => tester
      .widgetList<TrackTile>(find.byType(TrackTile))
      .map((t) => t.track.name)
      .toList();

  Finder header(String label) => find.descendant(
    of: find.byType(TrackTableHeader),
    matching: find.text(label),
  );

  testWidgets('wide desktop: header, album and date-added columns', (
    tester,
  ) async {
    await open(tester, const Size(1600, 900));
    expect(header(zh.trackColumnTitle), findsOneWidget);
    expect(header(zh.trackColumnAlbum), findsOneWidget);
    expect(header(zh.trackColumnAddedAt), findsOneWidget);
    expect(find.text('Album Three'), findsOneWidget);
    expect(find.text(zh.addedDaysAgo(3)), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'clicking a column name sorts, again reverses, third time restores',
    (tester) async {
      await open(tester, const Size(1600, 900));
      expect(rows(tester), ['Charlie', 'Alpha', 'Bravo']);

      await tester.tap(header(zh.trackColumnTitle));
      await settle(tester);
      expect(rows(tester), ['Alpha', 'Bravo', 'Charlie']);

      await tester.tap(header(zh.trackColumnTitle));
      await settle(tester);
      expect(rows(tester), ['Charlie', 'Bravo', 'Alpha']);

      await tester.tap(header(zh.trackColumnTitle));
      await settle(tester);
      expect(rows(tester), ['Charlie', 'Alpha', 'Bravo']);

      // Date added: newest → oldest, tracks without a date last
      await tester.tap(header(zh.trackColumnAddedAt));
      await settle(tester);
      expect(rows(tester), ['Charlie', 'Alpha', 'Bravo']);
    },
  );

  testWidgets('header sort clicks are remembered per playlist', (tester) async {
    await open(tester, const Size(1600, 900));

    await tester.tap(header(zh.trackColumnTitle));
    await settle(tester);
    expect(prefsOf(tester).playlistTrackSorts, {
      'synthetic-table-playlist': 'title',
    });

    await tester.tap(header(zh.trackColumnTitle));
    await settle(tester);
    expect(prefsOf(tester).playlistTrackSorts, {
      'synthetic-table-playlist': 'title:desc',
    });

    // A third tap returns to custom order: the entry is deleted rather than
    // storing 'custom'
    await tester.tap(header(zh.trackColumnTitle));
    await settle(tester);
    expect(prefsOf(tester).playlistTrackSorts, isEmpty);
  });

  testWidgets('remembered sort applies on open, only for that playlist', (
    tester,
  ) async {
    final seeded = AppPreferences.defaults.withPlaylistTrackSort(
      'synthetic-table-playlist',
      'title:desc',
    );
    await open(
      tester,
      const Size(1600, 900),
      initialValues: {'app_prefs': seeded.encode()},
    );
    expect(rows(tester), ['Charlie', 'Bravo', 'Alpha']);

    // Same tracks, different playlist id: no record, shown in custom order
    final other = SpotifyPlaylist(
      id: 'synthetic-other-playlist',
      name: 'Synthetic Other Playlist',
      ownerName: 'Tester',
      tracks: playlist.tracks,
      totalTracks: 3,
    );
    AppRoutes.openPlaylist(tester.element(find.byType(MainShell)), other);
    await settle(tester);
    expect(rows(tester), ['Charlie', 'Alpha', 'Bravo']);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'saved addedAt sort falls back to custom when the playlist has no dates',
    (tester) async {
      final noDates = SpotifyPlaylist(
        id: 'synthetic-no-dates-playlist',
        name: 'Synthetic No Dates Playlist',
        ownerName: 'Tester',
        tracks: [
          track('Charlie', 'Album Three'),
          track('Alpha', 'Album One'),
          track('Bravo', 'Album Two'),
        ],
        totalTracks: 3,
      );
      final seeded = AppPreferences.defaults.withPlaylistTrackSort(
        'synthetic-no-dates-playlist',
        'addedAt:desc',
      );
      await open(
        tester,
        const Size(1600, 900),
        initialValues: {'app_prefs': seeded.encode()},
        target: noDates,
      );

      expect(rows(tester), ['Charlie', 'Alpha', 'Bravo']);
      expect(find.text(zh.trackSortCustom), findsOneWidget);
      // The record is kept: once the added times are fetched, tracks still sort by
      // "Date added"
      expect(
        prefsOf(tester).playlistTrackSorts['synthetic-no-dates-playlist'],
        'addedAt:desc',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('sorting the playlist that is playing reorders what comes next', (
    tester,
  ) async {
    await open(tester, const Size(1600, 900));
    final playback = tester
        .element(find.byType(MainShell))
        .read<PlaybackProvider>();
    // Paused in this playlist, in its own order (as after a restart)
    await playback.playLocal(
      playlist.tracks[1],
      contextQueue: playlist.tracks,
      context: PlaybackContext.playlist(
        playlist.name,
        uri: playlist.contextUri,
      ),
      paused: true,
    );
    await settle(tester);
    List<String> next() => [for (final e in playback.upNext) e.track.name];
    expect(playback.currentTrack?.name, 'Alpha');
    expect(next(), ['Bravo']);

    // By title: Alpha, Bravo, Charlie
    await tester.tap(header(zh.trackColumnTitle));
    await settle(tester);
    expect(rows(tester), ['Alpha', 'Bravo', 'Charlie']);
    expect(playback.currentTrack?.name, 'Alpha');
    expect(next(), ['Bravo', 'Charlie']);
    expect(playback.playbackContext.reordered, isTrue);

    // Reversed: Alpha is the last one
    await tester.tap(header(zh.trackColumnTitle));
    await settle(tester);
    expect(rows(tester), ['Charlie', 'Bravo', 'Alpha']);
    expect(next(), isEmpty);

    // Back to the playlist's own order
    await tester.tap(header(zh.trackColumnTitle));
    await settle(tester);
    expect(next(), ['Bravo']);
    expect(playback.playbackContext.reordered, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sorting another playlist leaves the queue alone', (
    tester,
  ) async {
    await open(tester, const Size(1600, 900));
    final playback = tester
        .element(find.byType(MainShell))
        .read<PlaybackProvider>();
    await playback.playLocal(
      playlist.tracks.first,
      contextQueue: playlist.tracks,
      context: const PlaybackContext.playlist(
        'Other',
        uri: 'spotify:playlist:other',
      ),
      paused: true,
    );
    await settle(tester);
    await tester.tap(header(zh.trackColumnTitle));
    await settle(tester);
    expect(rows(tester), ['Alpha', 'Bravo', 'Charlie']);
    expect([for (final e in playback.upNext) e.track.name], ['Alpha', 'Bravo']);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'action row play sends the sorted order with a reordered context',
    (tester) async {
      final seeded = AppPreferences.defaults.withPlaylistTrackSort(
        'synthetic-table-playlist',
        'title',
      );
      await open(
        tester,
        const Size(1600, 900),
        initialValues: {'app_prefs': seeded.encode()},
      );

      (PlaybackContext, List<SpotifyTrack>, SpotifyTrack?)? captured;
      tester
          .element(find.byType(MainShell))
          .read<PlaybackProvider>()
          .remotePlay = (ctx, tracks, start) async {
        captured = (ctx, tracks, start);
        return true;
      };

      // The large play button in the action row (the collapsed title bar has
      // another, smaller one)
      final playButton = find.descendant(
        of: find.byType(CollectionActionRow),
        matching: find.byType(ContextPlayButton),
      );
      await tester.tap(playButton);
      await settle(tester);

      var (ctx, played, start) = captured!;
      expect(played.map((t) => t.name), ['Alpha', 'Bravo', 'Charlie']);
      expect(ctx.reordered, isTrue);
      expect(ctx.uri, playlist.contextUri);
      expect(start, isNull);

      // Back to custom order (title → desc → custom), then play uses the
      // playlist's original order;
      // remotePlay taking over doesn't change the local playback context, so the
      // button still counts as "not the current context" and another tap still
      // goes through playContext
      captured = null;
      await tester.tap(header(zh.trackColumnTitle));
      await settle(tester);
      await tester.tap(header(zh.trackColumnTitle));
      await settle(tester);
      expect(rows(tester), ['Charlie', 'Alpha', 'Bravo']);

      await tester.tap(playButton);
      await settle(tester);
      (ctx, played, start) = captured!;
      expect(played.map((t) => t.name), ['Charlie', 'Alpha', 'Bravo']);
      expect(ctx.reordered, isFalse);
      expect(ctx.uri, playlist.contextUri);
      expect(start, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'remembered sort while tracks still stream in: play waits for the full list',
    (tester) async {
      final seeded = AppPreferences.defaults.withPlaylistTrackSort(
        'synthetic-table-playlist',
        'title',
      );
      late _StreamingPlaylistApi streaming;
      await open(
        tester,
        const Size(1600, 900),
        initialValues: {'app_prefs': seeded.encode()},
        api: (storage) => streaming = _StreamingPlaylistApi(storage),
      );

      // Only two tracks in the first batch (3 total), still fetching
      streaming.pages.add(
        playlist.copyWith(tracks: playlist.tracks.take(2).toList()),
      );
      await settle(tester);
      expect(rows(tester), ['Alpha', 'Charlie']);

      (PlaybackContext, List<SpotifyTrack>, SpotifyTrack?)? captured;
      tester
          .element(find.byType(MainShell))
          .read<PlaybackProvider>()
          .remotePlay = (ctx, tracks, start) async {
        captured = (ctx, tracks, start);
        return true;
      };

      await tester.tap(
        find.descendant(
          of: find.byType(CollectionActionRow),
          matching: find.byType(ContextPlayButton),
        ),
      );
      await settle(tester);
      // Don't play before fetching finishes: otherwise only the two loaded tracks
      // would be queued
      expect(captured, isNull);

      streaming.pages.add(playlist);
      await streaming.pages.close();
      await settle(tester);

      final (ctx, played, start) = captured!;
      expect(played.map((t) => t.name), ['Alpha', 'Bravo', 'Charlie']);
      expect(ctx.reordered, isTrue);
      expect(start, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  Finder actionPlay() => find.descendant(
    of: find.byType(CollectionActionRow),
    matching: find.byType(ContextPlayButton),
  );

  (PlaybackContext, List<SpotifyTrack>, SpotifyTrack?)? Function() capturePlays(
    WidgetTester tester,
  ) {
    (PlaybackContext, List<SpotifyTrack>, SpotifyTrack?)? captured;
    tester
        .element(find.byType(MainShell))
        .read<PlaybackProvider>()
        .remotePlay = (ctx, tracks, start) async {
      captured = (ctx, tracks, start);
      return true;
    };
    return () => captured;
  }

  testWidgets(
    'cached snapshot still refreshing: play waits and uses the refreshed playlist',
    (tester) async {
      // Also wait when no sort is recorded (custom order): the cached old snapshot
      // may differ from the server's playlist order and tracks
      late _StreamingPlaylistApi streaming;
      await open(
        tester,
        const Size(1600, 900),
        api: (storage) => streaming = _StreamingPlaylistApi(storage),
      );
      expect(rows(tester), ['Charlie', 'Alpha', 'Bravo']);
      final captured = capturePlays(tester);

      await tester.tap(actionPlay());
      await settle(tester);
      expect(captured(), isNull);
      // The play button spins while waiting
      expect(
        find.descendant(
          of: actionPlay(),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );

      // The server's playlist changed order and gained a track
      final refreshed = playlist.copyWith(
        tracks: [
          playlist.tracks[2],
          track('Delta', 'Album Four'),
          playlist.tracks[0],
          playlist.tracks[1],
        ],
        totalTracks: 4,
      );
      streaming.pages.add(refreshed);
      await streaming.pages.close();
      await settle(tester);

      final (ctx, played, start) = captured()!;
      expect(played.map((t) => t.name), ['Bravo', 'Delta', 'Charlie', 'Alpha']);
      expect(ctx.reordered, isFalse);
      expect(start, isNull);
      expect(
        find.descendant(
          of: actionPlay(),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'tapping a song while refreshing starts it in the refreshed queue',
    (tester) async {
      late _StreamingPlaylistApi streaming;
      await open(
        tester,
        const Size(1600, 900),
        api: (storage) => streaming = _StreamingPlaylistApi(storage),
      );
      final captured = capturePlays(tester);

      await tester.tap(find.text('Alpha'));
      await settle(tester);
      expect(captured(), isNull);

      final refreshed = playlist.copyWith(
        tracks: [playlist.tracks[1], playlist.tracks[2], playlist.tracks[0]],
      );
      streaming.pages.add(refreshed);
      await streaming.pages.close();
      await settle(tester);

      final (_, played, start) = captured()!;
      expect(played.map((t) => t.name), ['Alpha', 'Bravo', 'Charlie']);
      expect(start?.name, 'Alpha');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'refresh fails: play falls back to the cached snapshot with a notice',
    (tester) async {
      late _StreamingPlaylistApi streaming;
      await open(
        tester,
        const Size(1600, 900),
        api: (storage) => streaming = _StreamingPlaylistApi(storage),
      );
      final captured = capturePlays(tester);

      await tester.tap(actionPlay());
      await settle(tester);
      expect(captured(), isNull);

      streaming.pages.addError(Exception('offline'));
      await streaming.pages.close();
      await settle(tester);

      final (_, played, _) = captured()!;
      expect(played.map((t) => t.name), ['Charlie', 'Alpha', 'Bravo']);
      expect(find.text(zh.playlistPlayingCachedCopy), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('in-playlist search filters rows and explains empty results', (
    tester,
  ) async {
    await open(tester, const Size(1600, 900));
    await tester.tap(find.byTooltip(zh.trackSearchHint));
    await settle(tester);

    await tester.enterText(find.byType(TextField).last, 'album two');
    await settle(tester);
    expect(rows(tester), ['Bravo']);

    await tester.enterText(find.byType(TextField).last, 'zzz');
    await settle(tester);
    expect(rows(tester), isEmpty);
    expect(find.text(zh.trackSearchNoResults('zzz')), findsOneWidget);

    await tester.tap(find.byTooltip(zh.trackSearchClose));
    await settle(tester);
    expect(rows(tester), hasLength(3));
  });

  testWidgets(
    'phone portrait: in-playlist search opens a full-width, tappable field',
    (tester) async {
      await open(tester, const Size(390, 844));

      // The collapsed tools (🔍 + sort button) are in the play button's row:
      // vertically centered with it, to its left
      final playButton = find.descendant(
        of: find.byType(CollectionActionRow),
        matching: find.byType(ContextPlayButton),
      );
      final playRect = tester.getRect(playButton);
      for (final f in [
        find.byTooltip(zh.trackSearchHint),
        find.text(zh.trackSortCustom),
      ]) {
        final r = tester.getRect(f);
        expect(
          (r.center.dy - playRect.center.dy).abs(),
          lessThan(4),
          reason: '收起的工具应与播放键同一行（纵向居中）',
        );
        expect(
          r.right,
          lessThanOrEqualTo(playRect.left + 1),
          reason: '收起的工具应在播放键左侧',
        );
      }

      await tester.tap(find.byTooltip(zh.trackSearchHint));
      await settle(tester);

      final field = find.byType(TextField).last;
      final size = tester.getSize(field);
      expect(size.width, greaterThan(180), reason: '手机竖屏下输入框应铺满工具行，不再是几十像素的小框');
      expect(size.height, greaterThanOrEqualTo(44), reason: '触控目标不小于 44');
      // The expanded input field gets its own row: its top edge is below the play
      // button's bottom edge
      expect(
        tester.getRect(field).top,
        greaterThanOrEqualTo(playRect.bottom),
        reason: '展开的输入框应单独一行，排在播放键下面',
      );

      // It can really be tapped into and typed in
      await tester.tap(field);
      await tester.enterText(field, 'bravo');
      await settle(tester);
      expect(rows(tester), ['Bravo']);

      // After collapsing, the tools return to the play button's row
      await tester.tap(find.byTooltip(zh.trackSearchClose));
      await settle(tester);
      final back = tester.getRect(find.byTooltip(zh.trackSearchHint));
      expect(
        (back.center.dy - tester.getRect(playButton).center.dy).abs(),
        lessThan(4),
        reason: '收起搜索后工具应回到播放键那一行',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'narrow phone: collapsed tools share the play row, search expands full-width',
    (tester) async {
      await open(tester, const Size(360, 780));
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip(zh.trackSearchHint));
      await settle(tester);
      final field = find.byType(TextField).last;
      final size = tester.getSize(field);
      expect(size.width, greaterThan(180), reason: '输入框独占一行铺满宽度');
      expect(size.height, greaterThanOrEqualTo(44), reason: '触控目标不小于 44');

      await tester.enterText(field, 'bravo');
      await settle(tester);
      expect(rows(tester), ['Bravo']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('compact view: no covers, artist column, remembered', (
    tester,
  ) async {
    await open(tester, const Size(1600, 900));
    expect(
      find.descendant(
        of: find.byType(TrackTile),
        matching: find.byType(CoverImage),
      ),
      findsWidgets,
    );

    await tester.tap(find.text(zh.trackSortCustom));
    await settle(tester);
    await tester.tap(find.text(zh.trackViewCompact));
    await settle(tester);

    expect(
      find.descendant(
        of: find.byType(TrackTile),
        matching: find.byType(CoverImage),
      ),
      findsNothing,
    );
    expect(header(zh.trackColumnArtist), findsOneWidget);
    final prefs = tester
        .element(find.byType(MainShell))
        .read<PreferencesProvider>()
        .prefs;
    expect(prefs.compactTrackList, isTrue);
    expect(tester.takeException(), isNull);
  });

  for (final width in const [900.0, 1100.0, 1280.0]) {
    testWidgets(
      'no overflow at ${width.round()} wide; extra columns fold away',
      (tester) async {
        await open(tester, Size(width, 800));
        expect(tester.takeException(), isNull);
        expect(header(zh.trackColumnTitle), findsOneWidget);
      },
    );
  }
}

/// Playlist tracks are pushed in batches by the test (simulating paged
/// fetching of a long playlist).
class _StreamingPlaylistApi extends SpotifyApiService {
  _StreamingPlaylistApi(StorageService storage) : super(storage.auth);

  final pages = StreamController<SpotifyPlaylist>();

  @override
  Stream<SpotifyPlaylist> watchPlaylist(String id) => pages.stream;
}
