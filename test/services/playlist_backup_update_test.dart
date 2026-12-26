import 'dart:convert';
import 'dart:io';

import 'package:flutify_app/l10n/l10n.dart';
import 'package:flutify_app/models/playlist.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/library_provider.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/services/backup/playlist_backup_service.dart';
import 'package:flutify_app/services/backup/public_playlist_checker.dart';
import 'package:flutify_app/services/spotify_api_service.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/settings/sections/backup_section.dart';
import 'package:flutify_app/ui/widgets/app_button.dart';
import 'package:flutify_app/ui/widgets/cover_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_library_source.dart';
import '../fixtures/sample_catalog.dart';

/// Answers from a map; anything else is "no clear answer".
class _FakeChecker extends PublicPlaylistChecker {
  _FakeChecker(this.answers)
    : super(client: MockClient((_) async => http.Response('', 500)));

  Map<String, bool> answers;
  final List<String> asked = [];

  @override
  Future<bool?> isPublic(String playlistId) async {
    asked.add(playlistId);
    return answers[playlistId];
  }
}

/// The signed-in account's reads.
class _FakeApi extends SpotifyApiService {
  _FakeApi(super.storage);

  final Map<String, SpotifyPlaylist> readable = {};
  final List<String> reads = [];

  @override
  bool get isConfigured => true;

  @override
  Future<SpotifyPlaylist> getPlaylist(String id) async {
    reads.add(id);
    return readable[id] ?? (throw SpotifyDataException.notFound);
  }
}

/// A made-up playlist id in Spotify's format.
String _id(String name) => name.padRight(22, '0');
String _numbered(int i) => 'p${'$i'.padLeft(21, '0')}';

void main() {
  const track1 = SampleCatalog.track1;
  const track2 = SampleCatalog.track2;
  const track3 = SampleCatalog.track3;

  final open = _id('open');
  final closed = _id('closed');
  final other = _id('other');

  late StorageService storage;
  late FakeLibrarySource source;
  late LibraryProvider library;
  late PreferencesProvider preferences;
  late Directory tempDir;
  late File diskFile;
  late _FakeChecker checker;
  late _FakeApi api;

  SpotifyPlaylist listed(String id, {String name = 'Mix', int total = 2}) =>
      SpotifyPlaylist(
        id: id,
        name: name,
        ownerName: 'Someone',
        totalTracks: total,
      );
  SpotifyPlaylist withTracks(
    String id,
    List<SpotifyTrack> tracks, {
    String name = 'Mix',
    int? total,
  }) => SpotifyPlaylist(
    id: id,
    name: name,
    ownerName: 'Someone',
    tracks: tracks,
    totalTracks: total ?? tracks.length,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'sp_auth_method': 'desktop',
      'sp_dc': 'local-sp-dc',
      'lib_account': 'local_user',
      'sp_username': 'local_user',
      'sp_display_name': 'Local User',
    });
    storage = await StorageService.init();
    source = FakeLibrarySource(accountId: 'local_user');
    library = LibraryProvider(storage.library, source: source);
    await library.whenLoaded();
    preferences = PreferencesProvider(storage.preferences);
    tempDir = Directory.systemTemp.createTempSync('flutify_backup_update_');
    diskFile = File('${tempDir.path}/playlist_backups.json');
    checker = _FakeChecker({});
    api = _FakeApi(storage.auth);
  });

  tearDown(() {
    library.dispose();
    preferences.dispose();
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    } on FileSystemException catch (_) {}
  });

  PlaylistBackupService create({
    Future<BackupAccountSnapshot> Function(String spDc)? remote,
  }) {
    final service = PlaylistBackupService(
      storage.auth,
      storage.preferences,
      storage.library,
      library: library,
      preferences: preferences,
      apiService: api,
      remoteFetcher: remote,
      publicChecker: checker,
      requestGap: Duration.zero,
      diskFile: diskFile,
    );
    addTearDown(service.dispose);
    return service;
  }

  Future<void> libraryHas(List<SpotifyPlaylist> playlists) async {
    source.playlists = playlists;
    await library.refresh();
  }

  SpotifyPlaylist own(PlaylistBackupService service, String id) =>
      service.currentAccountBackup!.playlists.firstWhere((p) => p.id == id);

  List<String> ids(List<SpotifyTrack> tracks) => [for (final t in tracks) t.id];

  group('本帐号的歌单', () {
    test('每次更新都查一遍公不公开，并读下全部曲目', () async {
      await libraryHas([listed(open), listed(closed, name: 'Closed')]);
      checker.answers = {open: true, closed: false};
      api.readable[open] = withTracks(open, [track1, track2]);
      api.readable[closed] = withTracks(closed, [track3]);
      final service = create()..configure(enabled: true);

      await service.backupAllAccounts();
      expect(own(service, open).publicAccess, isTrue);
      expect(ids(own(service, open).tracks), [track1.id, track2.id]);
      expect(own(service, closed).publicAccess, isFalse);
      expect(ids(own(service, closed).tracks), [track3.id]);

      // The library lists playlists without tracks: a change there must not
      // take the saved tracks and the mark away
      library.toggleLike(track1);
      expect(own(service, open).publicAccess, isTrue);
      expect(ids(own(service, open).tracks), [track1.id, track2.id]);

      // And it all survives a restart
      await service.pendingPersist;
      final reloaded = create();
      expect(own(reloaded, closed).publicAccess, isFalse);
      expect(ids(own(reloaded, closed).tracks), [track3.id]);
    });

    test('库里每次变动不会触发查询', () async {
      await libraryHas([listed(open)]);
      final service = create()..configure(enabled: true);
      library.toggleLike(track1);
      library.toggleLike(track2);
      await pumpEventQueue();
      expect(service.currentAccountBackup!.likedTracks, hasLength(2));
      expect(checker.asked, isEmpty);
      expect(api.reads, isEmpty);
    });

    test('公开的后来转成私密或被删：改标记，上次的名字和曲目都留着', () async {
      await libraryHas([listed(open, name: 'Road trip')]);
      checker.answers = {open: true};
      api.readable[open] = withTracks(open, [track1, track2]);
      final service = create()..configure(enabled: true);
      await service.backupAllAccounts();

      // Spotify keeps listing it, without a name
      checker.answers = {open: false};
      api.readable.clear();
      await libraryHas([listed(open, name: '', total: 0)]);
      await service.backupAllAccounts();

      final kept = own(service, open);
      expect(kept.publicAccess, isFalse);
      expect(kept.name, 'Road trip');
      expect(ids(kept.tracks), [track1.id, track2.id]);
    });

    test('查不出结果时保留上次的标记，连续没有答复就停下等下次', () async {
      final many = [for (var i = 0; i < 9; i++) _numbered(i)];
      await libraryHas([for (final id in many) listed(id, name: id)]);
      checker.answers = {for (final id in many) id: true};
      final service = create()..configure(enabled: true);
      await service.backupAllAccounts();
      checker.asked.clear();
      api.reads.clear();

      checker.answers = {};
      await service.backupAllAccounts();
      expect(checker.asked, hasLength(PlaylistBackupService.maxFailuresInRow));
      expect(api.reads, hasLength(PlaylistBackupService.maxFailuresInRow));
      expect(
        service.currentAccountBackup!.playlists.map((p) => p.publicAccess),
        everyElement(isTrue),
      );
    });

    test('只读到一部分时不覆盖完整的曲目；真的删了歌会跟着更新', () async {
      await libraryHas([listed(open)]);
      api.readable[open] = withTracks(open, [track1, track2, track3]);
      final service = create()..configure(enabled: true);
      await service.backupAllAccounts();

      api.readable[open] = withTracks(open, [track1], total: 3);
      await service.backupAllAccounts();
      expect(own(service, open).tracks, hasLength(3));

      api.readable[open] = withTracks(open, const [], total: 0);
      await service.backupAllAccounts();
      expect(own(service, open).tracks, hasLength(3));

      api.readable[open] = withTracks(open, [track1, track3]);
      await service.backupAllAccounts();
      expect(ids(own(service, open).tracks), [track1.id, track3.id]);
    });

    test('歌单太多时分几次读，每个都轮得到', () async {
      const limit = PlaylistBackupService.maxReadsPerUpdate;
      final many = [for (var i = 0; i < limit + 5; i++) _numbered(i)];
      await libraryHas([for (final id in many) listed(id, name: id)]);
      for (final id in many) {
        api.readable[id] = withTracks(id, [track1], name: id);
      }
      final service = create()..configure(enabled: true);
      await service.backupAllAccounts();
      expect(api.reads, many.take(limit));
      await service.backupAllAccounts();
      expect(api.reads.skip(limit).take(5), many.skip(limit));
      expect(
        service.currentAccountBackup!.playlists.map((p) => p.tracks.length),
        everyElement(1),
      );
    });

    test('本机自建的歌单以音乐库为准：清空了备份也跟着空', () async {
      final service = create()..configure(enabled: true);
      final mine = library.createPlaylist('Mine');
      library.addTrackToPlaylist(mine.id, track1);
      expect(own(service, mine.id).tracks, hasLength(1));
      library.removeTrackFromPlaylist(mine.id, track1.id);
      expect(own(service, mine.id).tracks, isEmpty);
    });

    test('不放进可导入的列表', () async {
      await libraryHas([listed(open)]);
      final service = create()..configure(enabled: true);
      expect(service.currentAccountBackup!.playlists, hasLength(1));
      expect(service.visibleAccounts, isEmpty);
      expect(service.allBackedUpPlaylists, isEmpty);
    });
  });

  group('其他帐号的歌单', () {
    BackupAccountSnapshot snapshot(List<SpotifyPlaylist> playlists) =>
        BackupAccountSnapshot(
          id: 'friend',
          displayName: 'Friend',
          likedTracks: const [track3],
          playlists: playlists,
        );

    test('添加后先存下 ID，再在后台标记', () async {
      checker.answers = {open: true, closed: false};
      final service = create(
        remote: (_) async => snapshot([
          withTracks(open, [track1]),
          withTracks(closed, [track2], name: 'Closed'),
        ]),
      )..configure(enabled: true);
      final account = await service.addAccountWithSpDc('friend-dc');
      expect(account.playlists.map((p) => p.id), [open, closed]);
      await pumpEventQueue();
      expect(
        {for (final p in service.allBackedUpPlaylists) p.id: p.publicAccess},
        {'backup_liked_friend': null, open: true, closed: false},
      );
    });

    test('读取失败得到的空列表不覆盖已有的备份', () async {
      var answer = snapshot([
        withTracks(open, [track1, track2]),
      ]);
      final service = create(remote: (_) async => answer)
        ..configure(enabled: true);
      await service.addAccountWithSpDc('friend-dc');

      answer = const BackupAccountSnapshot(id: 'friend', displayName: 'Friend');
      await service.backupAllAccounts();
      expect(service.visibleAccounts.single.likedTracks, hasLength(1));
      expect(service.visibleAccounts.single.playlists.single.tracks.length, 2);

      answer = snapshot([listed(open)]);
      await service.backupAllAccounts();
      expect(service.visibleAccounts.single.playlists.single.tracks.length, 2);
    });

    test('两个帐号都有同一个歌单：读到一次，两边都更新', () async {
      await libraryHas([listed(open)]);
      final service = create(
        remote: (_) async => snapshot([
          withTracks(open, [track1, track2]),
        ]),
      )..configure(enabled: true);
      await service.addAccountWithSpDc('friend-dc');
      await service.backupAllAccounts();
      expect(ids(own(service, open).tracks), [track1.id, track2.id]);
      expect(api.reads, isEmpty);
    });

    test('公开的按 ID 导入：不和同名歌单混，也不挡住帐号里的同名歌单', () async {
      final mine = _id('mine');
      await libraryHas([listed(mine)]);
      checker.answers = {open: true, closed: false, other: false};
      final service = create(
        remote: (_) async => snapshot([
          withTracks(open, [track1]),
          withTracks(closed, [track2], name: 'Closed'),
          withTracks(other, [track3], name: 'closed'),
        ]),
      )..configure(enabled: true);
      await service.addAccountWithSpDc('friend-dc');
      await pumpEventQueue();

      final all = service.allBackedUpPlaylists;
      // Without a public ID to go by, same-name playlists still become one
      expect(all.map((p) => p.id), ['backup_liked_friend', open, closed]);
      expect(ids(all.last.tracks), [track2.id, track3.id]);

      await service.importSelectedPlaylists(all.skip(1).toList());
      expect(library.playlists.map((p) => p.id), [closed, open, mine]);
      expect(ids(library.findPlaylist(open)!.tracks), [track1.id]);
      expect(ids(library.findPlaylist(closed)!.tracks), [track2.id, track3.id]);

      // Importing again takes the newer tracks instead of piling them up
      await service.importSelectedPlaylists([
        withTracks(open, [track2]).copyWith(publicAccess: true),
      ]);
      expect(ids(library.findPlaylist(open)!.tracks), [track2.id]);

      // The same after a restart
      final again = LibraryProvider(storage.library);
      addTearDown(again.dispose);
      expect(again.playlists.map((p) => p.id), [closed, open, mine]);
    });

    test('帐号里已经有的公开歌单，导入时不再存一份', () async {
      await libraryHas([listed(open)]);
      final service = create();
      await service.importSelectedPlaylists([
        withTracks(open, [track1]).copyWith(publicAccess: true),
      ]);
      expect(library.playlists.single.tracks, isEmpty);
      expect(library.unsyncedPlaylists, isEmpty);
    });
  });

  test('旧的备份文件没有新字段也能读', () {
    diskFile.writeAsStringSync(
      jsonEncode([
        {
          'id': 'friend',
          'displayName': 'Friend',
          'likedTracks': <Object>[],
          'playlists': [
            {
              'id': open,
              'name': 'Mix',
              'tracks': {
                'total': 1,
                'items': [
                  {'track': track1.toJson()},
                ],
              },
            },
          ],
        },
      ]),
    );
    final account = create().accounts.single;
    expect(account.playlistsUpdatedAt, isNull);
    expect(account.playlists.single.publicAccess, isNull);
    expect(ids(account.playlists.single.tracks), [track1.id]);
  });

  test('备份文件很大时在后台读：读完之前不写盘，读完接着备份', () async {
    final tracks = [
      for (var i = 0; i < 4000; i++)
        track1.copyWith(id: 'track$i', uri: 'spotify:track:track$i'),
    ];
    final saved = jsonEncode([
      BackupAccount(
        id: 'local_user',
        displayName: 'Local User',
        isCurrentAccount: true,
        playlists: [withTracks(open, tracks).copyWith(publicAccess: true)],
      ).toJson(),
    ]);
    expect(saved.length, greaterThan(1 << 20));
    diskFile.writeAsStringSync(saved);
    await libraryHas([listed(open)]);
    final service = create()..configure(enabled: true);
    expect(service.accounts, isEmpty);
    library.toggleLike(track2);
    expect(diskFile.readAsStringSync(), saved);

    await service.backupAllAccounts();
    expect(own(service, open).tracks, hasLength(tracks.length));
    expect(own(service, open).publicAccess, isTrue);
    expect(ids(service.currentAccountBackup!.likedTracks), [track2.id]);
    await service.pendingPersist;
    final reloaded = create();
    await reloaded.backupAllAccounts();
    expect(own(reloaded, open).tracks, hasLength(tracks.length));
  });

  group('自己抓取时', () {
    const total = 700;
    late List<String> requested;

    SpDcBackupFetcher fetcher({bool brokenPage = false, int count = 1}) =>
        SpDcBackupFetcher(
          client: MockClient((request) async {
            final url = request.url;
            http.Response json(Object body) =>
                http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
            if (url.path.endsWith('/rootlist')) {
              return json({
                'contents': {
                  'items': [
                    for (var i = 0; i < count; i++)
                      {'uri': 'spotify:playlist:${_numbered(i)}'},
                  ],
                  'metaItems': [
                    for (var i = 0; i < count; i++)
                      {
                        'attributes': {'name': 'p$i'},
                        'length': 1,
                      },
                  ],
                },
              });
            }
            if (url.path.contains('/playlist/v2/playlist/')) {
              final from = int.parse(url.queryParameters['from']!);
              requested.add('${url.pathSegments.last}@$from');
              if (brokenPage && from > 0) return http.Response('', 503);
              final size = count > 1 ? 1 : total;
              return json({
                'attributes': {'name': 'Long'},
                'length': size,
                'contents': {
                  'items': [
                    for (var i = from; i < size && i < from + 300; i++)
                      {'uri': 'spotify:track:t$i'},
                  ],
                },
              });
            }
            if (url.path.endsWith('/tracks')) {
              return json({
                'tracks': [
                  for (final id in url.queryParameters['ids']!.split(','))
                    {'id': id, 'name': id, 'uri': 'spotify:track:$id'},
                ],
              });
            }
            return http.Response('', 404);
          }),
        );

    setUp(() => requested = []);

    test('长歌单翻页读完；中途有一页读不到就算没读到', () async {
      const session = BackupSessionCredentials(spDc: '', accessToken: 'token');
      final read = await fetcher().openPlaylistReader(session);
      final full = await read(listed(open));
      expect(full!.tracks, hasLength(total));
      expect(requested, ['$open@0', '$open@300', '$open@600']);

      final broken = await fetcher(
        brokenPage: true,
      ).openPlaylistReader(session);
      expect(await broken(listed(open)), isNull);
    });

    test('超过 30 个歌单时，后面的也留下 ID', () async {
      final result = await fetcher(count: 34).fetchWithSession(
        const BackupSessionCredentials(
          spDc: '',
          accessToken: 'token',
          userId: 'friend',
          email: 'friend@example.com',
          displayName: 'Friend',
          avatarUrl: 'x',
        ),
      );
      expect(result.playlists, hasLength(34));
      expect(result.playlists[29].tracks, hasLength(1));
      expect(result.playlists[30].tracks, isEmpty);
      expect(result.playlists[33].id, _numbered(33));
      expect(requested, hasLength(30));
    });
  });

  group('设置里的列表', () {
    // The services are created inside runAsync: their futures belong to the
    // zone they were made in, and the test's own clock never runs those
    Future<void> pump(
      WidgetTester tester,
      PlaylistBackupService service,
    ) => tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<PreferencesProvider>.value(value: preferences),
          ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ChangeNotifierProvider<PlaylistBackupService>.value(value: service),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('zh'),
          home: Scaffold(body: SingleChildScrollView(child: BackupSection())),
        ),
      ),
    );

    testWidgets('本帐号的歌单直接列出来并标注来源和公不公开', (tester) async {
      await tester.runAsync(() async {
        await libraryHas([
          listed(open, name: 'Open one'),
          listed(closed, name: 'Closed one'),
          listed(other, name: 'Unknown one'),
        ]);
      });
      checker.answers = {open: true, closed: false};
      api.readable[open] = withTracks(open, [track1, track2]);
      api.readable[closed] = withTracks(closed, [track3]);
      preferences.update(preferences.prefs.copyWith(backupEnabled: true));
      final service = await tester.runAsync(() async {
        final service = create();
        await service.backupAllAccounts();
        return service;
      });
      await pump(tester, service!);

      expect(find.text('local_user（Local User）（本帐号）'), findsOneWidget);
      expect(find.text('来自本帐号 · 2 首歌曲 · Someone'), findsOneWidget);
      expect(find.text('来自本帐号 · 1 首歌曲 · Someone'), findsOneWidget);
      expect(find.text('来自本帐号 · 2 首歌曲（未保存） · Someone'), findsOneWidget);
      expect(find.text('公开'), findsOneWidget);
      expect(find.text('非公开'), findsOneWidget);
      // Nothing to select, nothing to import
      expect(find.byType(AppCheckbox), findsNothing);
      expect(find.textContaining('导入所选歌单'), findsNothing);
    });

    testWidgets('本帐号歌单多时先显示一部分，点显示全部展开', (tester) async {
      await tester.runAsync(
        () => libraryHas([
          for (var i = 0; i < 14; i++) listed(_numbered(i), name: 'List $i'),
        ]),
      );
      preferences.update(preferences.prefs.copyWith(backupEnabled: true));
      await pump(tester, create());
      expect(find.text('List 9'), findsOneWidget);
      expect(find.text('List 10'), findsNothing);

      await tester.ensureVisible(find.text('显示全部'));
      await tester.tap(find.text('显示全部'));
      await tester.pump();
      expect(find.text('List 13'), findsOneWidget);
      expect(find.text('显示全部'), findsNothing);
    });

    testWidgets('和其他帐号的歌单一起显示：各在各的帐号下面，封面和帐号名对齐', (tester) async {
      preferences.update(preferences.prefs.copyWith(backupEnabled: true));
      await tester.runAsync(() => libraryHas([listed(open, name: 'Mine')]));
      final service = await tester.runAsync(() async {
        final service = create(
          remote: (_) async => BackupAccountSnapshot(
            id: 'friend',
            displayName: 'Friend',
            playlists: [
              withTracks(other, [track1], name: 'Theirs'),
            ],
          ),
        );
        await service.addAccountWithSpDc('friend-dc');
        return service;
      });
      await pump(tester, service!);
      final account = tester.getTopLeft(
        find.text('local_user（Local User）（本帐号）'),
      );
      final cover = tester.getTopLeft(find.byType(CoverImage).last);
      expect(cover.dx, account.dx);
      expect(cover.dy, greaterThan(account.dy));
      expect(tester.getTopLeft(find.text('Theirs')).dy, lessThan(account.dy));
      expect(find.text('1 首歌曲 · Someone'), findsOneWidget);
    });
  });
}
