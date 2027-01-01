import 'dart:async';

import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/models/album.dart';
import 'package:flutify_app/models/artist.dart';
import 'package:flutify_app/models/editable_playlist.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/library_provider.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/widgets/menu/mobile_menu.dart';
import 'package:flutify_app/ui/widgets/track_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_library_source.dart';

const _track = SpotifyTrack(
  id: '4uLU6hMCjMI75M1A2tKUQC',
  name: 'Dancing in Starlight',
  uri: 'spotify:track:4uLU6hMCjMI75M1A2tKUQC',
  artists: [SpotifyArtist(id: 'a1', name: 'Sufjan Stevens')],
  album: SpotifyAlbum(id: 'al1', name: 'Seven Swans'),
);

/// Account playlists that arrive when [answer] completes.
class _SlowSource extends FakeLibrarySource {
  Completer<List<EditablePlaylist>> answer = Completer();
  int reads = 0;

  @override
  Future<List<EditablePlaylist>> fetchEditablePlaylists(SpotifyTrack track) {
    reads++;
    return answer.future;
  }
}

Future<LibraryProvider> _pumpMenu(
  WidgetTester tester, {
  double width = 390,
  bool morph = false,
  bool hyper = true,
  FakeLibrarySource? source,
}) async {
  SharedPreferences.setMockInitialValues({});
  final library = LibraryProvider(
    (await StorageService.init()).library,
    source: source,
  );
  tester.view.physicalSize = Size(width, 844) * tester.view.devicePixelRatio;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: library,
      child: MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          extensions: [
            FlutifyTokens(
              accent: const Color(0xff277af7),
              onAccent: Colors.white,
              glassSigma: 20,
              glassTint: 0.1,
              glassOpacity: 0.5,
              cornerScale: 1.0,
              squareCorners: false,
              hyperMaterial: hyper,
            ),
          ],
        ),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topRight,
            child: Builder(
              builder: (context) => IconButton(
                icon: const Icon(Icons.more_horiz),
                onPressed: () => TrackMenu.show(context, _track, morph: morph),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byIcon(Icons.more_horiz));
  await tester.pumpAndSettle();
  return library;
}

void main() {
  testWidgets('手机上的柔光玻璃曲目菜单：顶部快捷操作 + 分组菜单行与副标题', (tester) async {
    await _pumpMenu(tester);

    expect(find.byType(MobileMenuActionRow<Object>), findsOneWidget);
    for (final label in ['添加', '点赞', '分享']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('加入歌单'), findsOneWidget);
    expect(find.text('转至专辑'), findsOneWidget);
    // Subtitle
    expect(find.text('Seven Swans'), findsOneWidget);
    expect(find.text('Sufjan Stevens'), findsOneWidget);
    expect(find.text('Dancing in Starlight'), findsOneWidget);
  });

  testWidgets('快捷操作「点赞」直接执行并关闭菜单', (tester) async {
    final library = await _pumpMenu(tester);

    await tester.tap(find.text('点赞'));
    await tester.pumpAndSettle();

    expect(library.isLiked(_track.id), isTrue);
    expect(find.byType(MobileMenuActionRow<Object>), findsNothing);
  });

  testWidgets('桌面宽度同样使用柔光玻璃快捷菜单', (tester) async {
    await _pumpMenu(tester, width: 1280);

    expect(find.byType(MobileMenuActionRow<Object>), findsOneWidget);
    expect(find.text('加入歌单'), findsOneWidget);
  });

  group('⋯ 菜单的「加入歌单」列出账号里的歌单（issue #207）', () {
    const loading = ValueKey('apple-more-menu-loading');
    const back = ValueKey('apple-more-menu-back');
    const mine = EditablePlaylist(uri: 'spotify:playlist:aaa', name: '通勤');
    const has = EditablePlaylist(
      uri: 'spotify:playlist:bbb',
      name: '睡前',
      containsTrack: true,
    );

    Future<void> openSubmenu(WidgetTester tester) async {
      await tester.tap(find.text('加入歌单'));
      // Not pumpAndSettle: the progress row keeps spinning until the answer
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    for (final hyper in [true, false]) {
      testWidgets('${hyper ? '柔光玻璃' : '默认材质'}：先显示加载，读到后列出，点选写进账号歌单', (
        tester,
      ) async {
        final source = _SlowSource();
        final library = await _pumpMenu(
          tester,
          morph: true,
          hyper: hyper,
          source: source,
        );
        final local = library.createPlaylist('本机歌单');
        expect(source.reads, 0, reason: '只打开菜单时不发请求');

        await openSubmenu(tester);
        expect(source.reads, 1);
        expect(find.text(local.name), findsOneWidget);
        expect(find.byKey(loading), findsOneWidget);
        expect(find.text('通勤'), findsNothing);

        source.answer.complete([mine, has]);
        await tester.pumpAndSettle();
        expect(find.byKey(loading), findsNothing);
        expect(find.text(local.name), findsOneWidget);
        expect(find.text('通勤'), findsOneWidget);
        expect(find.text('睡前'), findsOneWidget);

        await tester.tap(find.text('通勤'));
        await tester.pumpAndSettle();
        expect(source.writes, ['add:spotify:playlist:aaa:${_track.id}']);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('已经在歌单里的歌不重复添加', (tester) async {
      final source = FakeLibrarySource()..editable = const [has];
      await _pumpMenu(tester, morph: true, source: source);
      await openSubmenu(tester);
      await tester.tap(find.text('睡前'));
      await tester.pumpAndSettle();
      expect(source.writes, isEmpty);
    });

    testWidgets('读取失败时收起加载行，仍可新建歌单', (tester) async {
      final source = FakeLibrarySource()..editableError = StateError('offline');
      await _pumpMenu(tester, morph: true, source: source);
      await openSubmenu(tester);
      expect(find.byKey(loading), findsNothing);
      expect(find.text('新建歌单'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('加载中返回上一级或关掉菜单都不出错，再进去不重复请求', (tester) async {
      final source = _SlowSource();
      await _pumpMenu(tester, morph: true, source: source);
      await openSubmenu(tester);
      await tester.tap(find.byKey(back));
      await tester.pumpAndSettle();
      expect(find.byKey(loading), findsNothing);

      await openSubmenu(tester);
      expect(source.reads, 1);
      expect(find.byKey(loading), findsOneWidget);

      await tester.tapAt(const Offset(10, 830));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      source.answer.complete([mine]);
      await tester.pumpAndSettle();
      expect(find.text('通勤'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
