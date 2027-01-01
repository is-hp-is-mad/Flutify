import 'dart:async';
import 'dart:io';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutify_app/l10n/app_locale.dart';
import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/models/app_preferences.dart';
import 'package:flutify_app/models/artist.dart';
import 'package:flutify_app/models/lyrics_source.dart';
import 'package:flutify_app/models/playback_context.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/models/track_sort.dart';
import 'package:flutify_app/providers/auth_provider.dart';
import 'package:flutify_app/providers/download_provider.dart';
import 'package:flutify_app/providers/library_provider.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/providers/spotify_provider.dart';
import 'package:flutify_app/services/auth/spotify_auth_service.dart';
import 'package:flutify_app/services/protocol/playplay_track_audio_source.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/library/downloaded_songs_screen.dart';
import 'package:flutify_app/ui/screens/library/library_screen.dart';
import 'package:flutify_app/ui/widgets/track_actions/track_download_dialog.dart';
import 'package:flutify_app/ui/widgets/track_table/track_table_columns.dart';
import 'package:flutify_app/ui/widgets/track_table/track_table_header.dart';
import 'package:flutify_app/ui/widgets/track_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'fakes/fake_audio_player_service.dart';
import 'fakes/fake_track_audio_source.dart';

const song = SpotifyTrack(
  id: 'one',
  name: 'First',
  artists: [SpotifyArtist(id: 'a', name: 'Piano')],
);
const other = SpotifyTrack(id: 'two', name: 'Second');

class _Picker extends FileSelectorPlatform {
  _Picker(this.target);
  final String target;

  @override
  Future<FileSaveLocation?> getSaveLocation({
    List<XTypeGroup>? acceptedTypeGroups,
    SaveDialogOptions options = const SaveDialogOptions(),
  }) async => FileSaveLocation(target);
}

class _NoLyrics extends Fake implements SpotifyProvider {
  @override
  List<LyricsSource> get selectableLyricsSources => [];

  @override
  LyricsSource? lyricsSourceFor(String trackId) => null;
}

class _PendingAudio extends Fake implements PlayPlayTrackAudioSource {
  final pending = Completer<File>();

  @override
  Future<File> downloadTrackOgg(
    String id, {
    void Function(double)? onProgress,
  }) {
    onProgress?.call(0.35);
    return pending.future;
  }
}

void main() {
  late Directory dir;
  late StorageService storage;
  late DownloadProvider downloads;
  late FakeAudioPlayerService audio;
  late FakeTrackAudioSource loader;
  late PlaybackProvider playback;

  String path(String name) => '${dir.path}/$name';
  Future<String> save(SpotifyTrack track) => downloads.download(
    track,
    (report) async => File(path('cache')).writeAsString('OggS audio'),
    destination: path('${track.id}.ogg'),
  );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('flutify-downloads-');
    storage = StorageService.ephemeral();
    downloads = DownloadProvider(storage.library);
    loader = FakeTrackAudioSource();
    audio = FakeAudioPlayerService();
    playback = PlaybackProvider(
      audio,
      storage.playback,
      downloads: downloads,
      audioLoader: loader,
    );
  });

  tearDown(() {
    playback.dispose();
    downloads.dispose();
    dir.deleteSync(recursive: true);
  });

  test(
    'restores exports independently of cache and removes only audio',
    () async {
      final file = File(await save(song));
      await File(path('cache')).delete();
      final lyrics = await File(path('one.lrc')).writeAsString('lyrics');
      final restored = DownloadProvider(storage.library);
      addTearDown(restored.dispose);
      expect(restored.status(song), 1);
      expect(restored.songs.single.track.artistNames, 'Piano');
      expect(restored.open(song.id).path, file.path);
      await restored.remove(restored.songs.single);
      expect(file.existsSync(), isFalse);
      expect(lyrics.existsSync(), isTrue);
      expect(restored.status(song), isNull);
      expect(DownloadProvider(storage.library).count, 0);
    },
  );

  test(
    'only tracks Flutify downloads: ignores external files, drops missing or replaced files',
    () async {
      await File(path('Piano - First.ogg')).writeAsString('OggS external');
      await downloads.refresh();
      expect(downloads.songs, isEmpty);
      expect(downloads.status(song), isNull);

      final saved = File(await save(song));
      expect(downloads.status(song), 1);
      expect(downloads.open(song.id).path, saved.path);

      // Replacing the file with audio from another source must block playback
      // immediately and remove it on refresh.
      await saved.writeAsString('OggS replaced by another source');
      expect(() => downloads.open(song.id), throwsA(isA<Exception>()));
      await downloads.refresh();
      expect(downloads.status(song), isNull);
      expect(downloads.count, 0);

      // Persisted synthetic local-* records are ignored on restore.
      await storage.library.writeJsonList('downloaded_songs_v1', [
        DownloadedSong(
          const SpotifyTrack(
            id: 'local-external',
            uri: 'flutify:local-external',
            name: 'External',
          ),
          saved.path,
          saved.lengthSync(),
          saved.lastModifiedSync(),
        ).toJson(),
      ]);
      final restored = DownloadProvider(storage.library);
      addTearDown(restored.dispose);
      expect(restored.songs, isEmpty);
    },
  );

  test('local queue never opens or prefetches an online source', () async {
    final first = await save(song);
    final second = await save(other);
    await playback.playLocal(
      song,
      contextQueue: [song, other],
      context: const PlaybackContext.collection(
        'Downloads',
        uri: DownloadProvider.collectionUri,
      ),
    );
    await playback.nextTrack();
    expect(audio.playedFiles, [first, second]);
    expect(loader.loaded, isEmpty);
    expect(loader.prefetched, isEmpty);
    await playback.playTrack(song);
    expect(loader.loaded, ['one']);
  });

  test(
    'removing an upcoming download updates the active local queue',
    () async {
      await save(song);
      await save(other);
      await playback.playLocal(
        song,
        contextQueue: [song, other],
        context: const PlaybackContext.collection(
          'Downloads',
          uri: DownloadProvider.collectionUri,
        ),
      );
      expect(playback.upNext.single.track.id, other.id);
      await downloads.remove(
        downloads.songs.firstWhere((s) => s.track.id == other.id),
      );
      expect(playback.upNext, isEmpty);
      expect(playback.currentTrack?.id, song.id);
    },
  );

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    Size size = const Size(390, 824),
    Locale locale = const Locale('zh'),
  }) async {
    tester.view.physicalSize = size * tester.view.devicePixelRatio;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: downloads),
          ChangeNotifierProvider.value(value: playback),
          ChangeNotifierProvider(
            create: (_) => LibraryProvider(storage.library),
          ),
          ChangeNotifierProvider(
            create: (_) => AuthProvider(SpotifyAuthService(storage.auth)),
          ),
        ],
        child: MaterialApp(
          locale: locale,
          supportedLocales: AppLocale.supportedLocales,
          localizationsDelegates: AppLocale.delegates,
          home: home,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'confirm closes the dialog while the song row tracks the export',
    (tester) async {
      final picker = FileSelectorPlatform.instance;
      FileSelectorPlatform.instance = _Picker(path('one.ogg'));
      addTearDown(() => FileSelectorPlatform.instance = picker);
      final source = _PendingAudio();
      await pump(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TrackTile(
              track: song,
              showLike: false,
              showDuration: false,
              onTap: () => showDialog<void>(
                context: context,
                builder: (_) => TrackDownloadDialog(
                  track: song,
                  audioSource: source,
                  spotify: _NoLyrics(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('First'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始下载'));
      await tester.pumpAndSettle();
      expect(find.byType(TrackDownloadDialog), findsNothing);
      expect(find.byTooltip('下载中 35%'), findsOneWidget);
      source.pending.complete(
        File(path('cache'))..writeAsStringSync('OggS audio'),
      );
      for (var i = 0; downloads.status(song) != 1 && i < 50; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.byTooltip('已下载'), findsOneWidget);
      expect(downloads.songs.single.path, path('one.ogg'));
    },
  );

  testWidgets(
    'download status sits left of duration without shifting like or duration',
    (tester) async {
      const downloadedTrack = SpotifyTrack(
        id: 'one',
        name: 'Downloaded Track',
        durationMs: 276000,
      );
      const plainTrack = SpotifyTrack(
        id: 'two',
        name: 'Plain Track',
        durationMs: 282000,
      );
      const downloadingTrack = SpotifyTrack(
        id: 'three',
        name: 'Downloading Track',
        durationMs: 286000,
      );
      await tester.runAsync(() => save(downloadedTrack));
      final pending = Completer<File>();
      final attempt = downloads.download(downloadingTrack, (report) {
        report(0.4);
        return pending.future;
      }, destination: path('three.ogg'));
      addTearDown(() async {
        if (!pending.isCompleted) {
          attempt.ignore();
          pending.completeError(StateError('cleanup'));
        }
      });

      await pump(
        tester,
        const Scaffold(
          body: Column(
            children: [
              TrackTile(track: plainTrack),
              TrackTile(track: downloadedTrack),
              TrackTile(track: downloadingTrack),
            ],
          ),
        ),
      );

      final heartPlain = tester.getRect(
        find.descendant(
          of: find.widgetWithText(TrackTile, 'Plain Track'),
          matching: find.byIcon(Icons.favorite_border_rounded),
        ),
      );
      final heartDownloaded = tester.getRect(
        find.descendant(
          of: find.widgetWithText(TrackTile, 'Downloaded Track'),
          matching: find.byIcon(Icons.favorite_border_rounded),
        ),
      );
      final heartDownloading = tester.getRect(
        find.descendant(
          of: find.widgetWithText(TrackTile, 'Downloading Track'),
          matching: find.byIcon(Icons.favorite_border_rounded),
        ),
      );
      expect(heartDownloaded.left, heartPlain.left);
      expect(heartDownloaded.width, heartPlain.width);
      expect(heartDownloading.left, heartPlain.left);
      expect(heartDownloading.width, heartPlain.width);

      final durationPlain = tester.getRect(find.text('4:42'));
      final durationDownloaded = tester.getRect(find.text('4:36'));
      final durationDownloading = tester.getRect(find.text('4:46'));
      expect(durationDownloaded.right, durationPlain.right);
      expect(durationDownloading.right, durationPlain.right);

      final badge = tester.getRect(find.byIcon(Icons.arrow_downward_rounded));
      expect(badge.right, lessThan(durationDownloaded.left));
      // 16dp circle (Icon fills 16x16 box) + 4dp slot padding + 10dp endGap.
      expect(durationDownloaded.left - badge.right, closeTo(14, 0.5));
      expect(badge.left, greaterThan(heartDownloaded.right));

      final ring = tester.getRect(find.byType(CircularProgressIndicator));
      expect(ring.right, lessThan(durationDownloading.left));
      expect(durationDownloading.left - ring.right, closeTo(14, 0.5));
      expect(ring.left, greaterThan(heartDownloading.right));

      // Verify desktop header keeps clock aligned with row duration.
      const columns = TrackTableColumns();
      await pump(
        tester,
        Scaffold(
          body: Column(
            children: [
              TrackTableHeaderContent(
                columns: columns,
                sort: TrackSort.custom,
                onSort: (_) {},
              ),
              const TrackTile(track: plainTrack, columns: columns),
              const TrackTile(track: downloadedTrack, columns: columns),
            ],
          ),
        ),
        size: const Size(1000, 800),
      );
      final clockRect = tester.getRect(find.byIcon(Icons.schedule_rounded));
      expect(
        tester.getRect(find.text('4:42')).right,
        closeTo(clockRect.right, 0.1),
      );
      expect(
        tester.getRect(find.text('4:36')).right,
        closeTo(clockRect.right, 0.1),
      );
      // Verify pending download tearDown finishes cleanly inside the test.
      final failure = expectLater(attempt, throwsStateError);
      pending.completeError(StateError('done'));
      await failure;
    },
  );

  testWidgets(
    'only the downloading row shows progress, clears on error and can retry',
    (tester) async {
      await pump(
        tester,
        const Scaffold(
          body: Column(
            children: [
              TrackTile(track: song, showLike: false, showDuration: false),
              TrackTile(track: other, showLike: false, showDuration: false),
            ],
          ),
        ),
      );
      expect(find.byType(CircularProgressIndicator), findsNothing);
      final pending = Completer<File>();
      final attempt = downloads.download(song, (report) {
        report(0.35);
        return pending.future;
      }, destination: path('one.ogg'));
      await tester.pump();
      final ring = find.byType(CircularProgressIndicator);
      expect(tester.widget<CircularProgressIndicator>(ring).value, 0.35);
      expect(
        tester.getCenter(ring).dx,
        lessThan(
          tester.getCenter(find.byIcon(Icons.more_vert_rounded).first).dx,
        ),
      );
      await expectLater(save(song), throwsStateError);
      final failure = expectLater(attempt, throwsStateError);
      pending.completeError(StateError('network'));
      await failure;
      await tester.pump();
      expect(ring, findsNothing);
      expect(downloads.count, 0);
      await tester.runAsync(() => save(song));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.arrow_downward_rounded), findsOneWidget);
      expect(ring, findsNothing);
    },
  );

  test(
    'filtered ordering survives refresh, restart and new downloads',
    () async {
      await save(song);
      await save(other);
      await save(const SpotifyTrack(id: 'three', name: 'Third'));
      final before = downloads.songs;
      final desired = [before[2], before[1], before[0]];
      await downloads.setOrder([before[2], before[0]]);
      await downloads.refresh();
      expect(downloads.songs, desired);
      await save(const SpotifyTrack(id: 'four', name: 'Fourth'));
      final restored = DownloadProvider(storage.library);
      addTearDown(restored.dispose);
      expect(restored.songs.map((s) => s.track.id), [
        'four',
        ...desired.map((s) => s.track.id),
      ]);
    },
  );

  test(
    'batch deletion retains changed files and persists successful removals',
    () async {
      await save(song);
      await save(other);
      await File(path('one.ogg')).writeAsString('replacement file');
      await expectLater(downloads.removeAll(downloads.songs), throwsStateError);
      expect(downloads.songs.single.track.id, 'one');
      expect(File(path('one.ogg')).readAsStringSync(), 'replacement file');
      expect(File(path('two.ogg')).existsSync(), isFalse);
      final restored = DownloadProvider(storage.library);
      addTearDown(restored.dispose);
      expect(restored.songs.single.track.id, 'one');
    },
  );

  testWidgets('says that it only holds songs downloaded in Flutify', (
    tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    for (final saved in [false, true]) {
      if (saved) await tester.runAsync(() => save(song));
      for (final language in [
        AppLanguage.zh,
        AppLanguage.zhHant,
        AppLanguage.en,
        AppLanguage.ja,
      ]) {
        final locale = AppLocale.localeFor(language)!;
        final l10n = await AppLocalizations.delegate.load(locale);
        // The smallest layout that the interface size setting allows
        await pump(
          tester,
          const DownloadedSongsScreen(),
          size: const Size(320, 400),
          locale: locale,
        );
        expect(tester.takeException(), isNull, reason: '$locale');
        final note = find.text(l10n.downloadsOnlyNote);
        expect(note, findsOneWidget);
        expect(tester.getRect(note).right, lessThanOrEqualTo(320));
        expect(l10n.downloadsOnlyShort, contains('Flutify'));
      }
    }
  });

  testWidgets('swiping left plays the local file next from an online queue', (
    tester,
  ) async {
    await tester.runAsync(() => save(song));
    await pump(tester, const DownloadedSongsScreen());
    await playback.playTrack(other);
    await tester.pump();
    await tester.drag(find.text('First'), const Offset(-250, 0));
    await tester.pumpAndSettle();
    expect(playback.userQueue.first.track.id, song.id);
    expect(downloads.count, 1);
    expect(loader.prefetched, isEmpty);
    await playback.nextTrack();
    expect(audio.playedFiles.last, path('one.ogg'));
    expect(loader.loaded, [other.id]);
  });

  testWidgets(
    'long press selects, drag and sort preserve selection, delete needs confirmation',
    (tester) async {
      await tester.runAsync(() async {
        await save(song);
        await save(other);
      });
      await pump(tester, const DownloadedSongsScreen());
      expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
      await tester.longPress(find.text('First'));
      await tester.pumpAndSettle();
      expect(find.text('已选 1 / 2 首'), findsOneWidget);
      expect(find.byIcon(Icons.drag_handle_rounded), findsNWidgets(2));
      expect(audio.playedFiles, isEmpty);
      await tester.tap(find.byTooltip('排序方式'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('标题'));
      await tester.pumpAndSettle();
      expect(downloads.songs.first.track.id, 'one');
      final handle = find.byIcon(Icons.drag_handle_rounded).first;
      await tester.timedDrag(
        handle,
        const Offset(0, 88),
        const Duration(milliseconds: 600),
      );
      await tester.pumpAndSettle();
      expect(downloads.songs.first.track.id, 'two');
      expect(find.text('已选 1 / 2 首'), findsOneWidget);
      await tester.tap(find.text('Second'));
      await tester.pumpAndSettle();
      expect(find.text('已选 2 / 2 首'), findsOneWidget);
      await tester.tap(find.text('取消全选'));
      await tester.pumpAndSettle();
      expect(find.text('已选 0 / 2 首'), findsOneWidget);
      await tester.tap(find.text('选择全部'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('移除下载'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(downloads.count, 2);
      await tester.tap(find.byTooltip('移除下载'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      for (var i = 0; downloads.songs.isNotEmpty && i < 50; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(downloads.songs, isEmpty);
      expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
      expect(File(path('one.ogg')).existsSync(), isFalse);
      expect(File(path('two.ogg')).existsSync(), isFalse);
    },
  );

  testWidgets(
    'library opens downloads, searches by artist, plays and confirms removal',
    (tester) async {
      await tester.runAsync(() async {
        await save(song);
        await save(other);
      });
      await pump(tester, LibraryScreen(onOpenSettings: () {}));
      await tester.tap(find.text('已下载的歌曲'));
      await tester.pumpAndSettle();
      expect(find.text('Second'), findsOneWidget);
      await tester.tap(find.byTooltip('搜索歌曲或艺人'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'piano');
      await tester.pumpAndSettle();
      expect(find.text('Second'), findsNothing);
      await tester.tap(find.text('First'));
      await tester.pump();
      expect(audio.playedFiles, [path('one.ogg')]);
      expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
      await tester.drag(find.text('First'), const Offset(250, 0));
      await tester.pumpAndSettle();
      expect(find.textContaining('one.ogg'), findsOneWidget);
      expect(downloads.count, 2);
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      // File IO completes in real time; flush the test zone between awaits.
      for (var i = 0; downloads.count == 2 && i < 50; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(downloads.count, 1);
      expect(find.text('First'), findsNothing);
      expect(File(path('one.ogg')).existsSync(), isFalse);
    },
  );
}
