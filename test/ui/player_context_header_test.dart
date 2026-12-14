import 'dart:async';

import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/models/artist.dart';
import 'package:flutify_app/models/connect_cluster.dart';
import 'package:flutify_app/models/playback_context.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/connect_provider.dart';
import 'package:flutify_app/services/connect/connect_service.dart';
import 'package:flutify_app/ui/screens/player/player_scene_chrome.dart';
import 'package:flutify_app/ui/widgets/marquee_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'connect_ui_test.dart' show FakeConnectService, syntheticCluster;

void main() {
  final zh = lookupAppLocalizations(const Locale('zh'));

  Future<void> pumpHeader(
    WidgetTester tester,
    PlaybackContext ctx, {
    SpotifyTrack? track,
  }) => tester.pumpWidget(
    MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: SizedBox(
            width: 120,
            child: PlayerContextHeader(playbackContext: ctx, track: track),
          ),
        ),
      ),
    ),
  );

  group('PlayerContextHeader', () {
    testWidgets('有名字：两行，类型行只做省略', (tester) async {
      await pumpHeader(
        tester,
        const PlaybackContext.playlist('Lofi', uri: 'spotify:playlist:l'),
      );
      expect(find.text(zh.playingFromPlaylist), findsOneWidget);
      expect(find.text('Lofi'), findsOneWidget);
      expect(find.byType(MarqueeText), findsNothing);
    });

    testWidgets('名字为空：不留空行，类型行可滚动', (tester) async {
      await pumpHeader(tester, PlaybackContext.fromUri('spotify:album:a'));
      final texts = tester
          .widgetList<Text>(find.byType(Text))
          .where((t) => (t.data ?? '').isEmpty);
      expect(texts, isEmpty, reason: 'no blank second line');
      expect(
        find.byWidgetPredicate(
          (w) => w is MarqueeText && w.text == zh.playingFromAlbum,
        ),
        findsOneWidget,
      );
    });

    testWidgets('名字补上后高度过渡到两行', (tester) async {
      await pumpHeader(tester, PlaybackContext.fromUri('spotify:album:a'));
      final oneLine = tester.getSize(find.byType(PlayerContextHeader)).height;
      await pumpHeader(
        tester,
        PlaybackContext.fromUri('spotify:album:a', name: 'Album A'),
      );
      await tester.pumpAndSettle();
      final twoLines = tester.getSize(find.byType(PlayerContextHeader)).height;
      expect(twoLines, greaterThan(oneLine));
      expect(find.text('Album A'), findsOneWidget);
    });

    const love = SpotifyTrack(
      id: 'love',
      name: 'This is love',
      artists: [SpotifyArtist(id: 'z', name: '周興哲')],
    );
    const lofi = SpotifyTrack(
      id: 'lofi',
      name: 'Lofi Song',
      artists: [SpotifyArtist(id: 'y', name: 'Someone')],
    );

    testWidgets('搜索结果：第二行是当前歌曲，不是搜索词', (tester) async {
      await pumpHeader(
        tester,
        const PlaybackContext.search('this is the one'),
        track: love,
      );
      expect(find.text(zh.playingFromSearch), findsOneWidget);
      expect(find.text('This is love'), findsOneWidget);
      expect(find.text('this is the one'), findsNothing);

      // Auto-advance to the next track: the second line follows
      await pumpHeader(
        tester,
        const PlaybackContext.search('this is the one'),
        track: lofi,
      );
      expect(find.text('Lofi Song'), findsOneWidget);
    });

    testWidgets('队列 / 推荐也显示当前歌曲；歌单仍显示歌单名', (tester) async {
      await pumpHeader(tester, PlaybackContext.queue, track: love);
      expect(find.text(zh.playingFromQueue), findsOneWidget);
      expect(find.text('This is love'), findsOneWidget);

      await pumpHeader(
        tester,
        const PlaybackContext.autoplay(uri: 'spotify:playlist:radio'),
        track: love,
      );
      expect(find.text(zh.playingAutoplay), findsOneWidget);
      expect(find.text('This is love'), findsOneWidget);

      await pumpHeader(
        tester,
        const PlaybackContext.playlist('Night Run', uri: 'spotify:playlist:n'),
        track: love,
      );
      expect(find.text('Night Run'), findsOneWidget);
      expect(find.text('This is love'), findsNothing);
    });

    testWidgets('自动续播：只有一行「为你推荐」', (tester) async {
      await pumpHeader(
        tester,
        const PlaybackContext.autoplay(uri: 'spotify:playlist:radio'),
      );
      expect(
        find.byWidgetPredicate(
          (w) => w is MarqueeText && w.text == zh.playingAutoplay,
        ),
        findsOneWidget,
      );
      expect(find.byType(Text), findsOneWidget);
    });
  });

  group('ConnectProvider.remoteContext', () {
    late FakeConnectService service;
    setUp(() => service = FakeConnectService());

    ConnectCluster withPlayer(ConnectPlayerState player) {
      final base = syntheticCluster();
      return ConnectCluster(
        activeDeviceId: base.activeDeviceId,
        devices: base.devices,
        serverTimestampMs: base.serverTimestampMs,
        player: player,
      );
    }

    test('服务端没给名字时按 URI 补一次，之后从缓存取', () async {
      final requests = <String>[];
      final names = Completer<String>();
      final connect = ConnectProvider(
        service,
        available: () => true,
        resolveTrack: (_) async => null,
        resolveContextName: (uri) {
          requests.add(uri);
          return names.future;
        },
      );
      addTearDown(connect.dispose);
      service.setStatus(ConnectStatus.online);
      const player = ConnectPlayerState(
        trackUri: 'spotify:track:t',
        contextUri: 'spotify:album:a',
        isPlaying: true,
      );
      service.push(withPlayer(player));
      await Future<void>.delayed(Duration.zero);
      expect(connect.remoteContext.kind, PlaybackContextKind.album);
      expect(connect.remoteContext.name, isEmpty);

      var notified = 0;
      connect.addListener(() => notified++);
      names.complete('Album A');
      await Future<void>.delayed(Duration.zero);
      expect(connect.remoteContext.name, 'Album A');
      expect(notified, greaterThan(0));

      service.push(withPlayer(player));
      await Future<void>.delayed(Duration.zero);
      expect(requests, ['spotify:album:a']);
    });

    test('服务端给了 context_description 就不请求；队列插播显示队列', () async {
      final requests = <String>[];
      final connect = ConnectProvider(
        service,
        available: () => true,
        resolveTrack: (_) async => null,
        resolveContextName: (uri) async {
          requests.add(uri);
          return 'x';
        },
      );
      addTearDown(connect.dispose);
      service.setStatus(ConnectStatus.online);
      service.push(
        withPlayer(
          const ConnectPlayerState(
            trackUri: 'spotify:track:t',
            contextUri: 'spotify:playlist:p',
            contextDescription: 'Server Name',
            trackProvider: 'queue',
            isPlaying: true,
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(requests, isEmpty);
      expect(connect.remoteContext.kind, PlaybackContextKind.queue);
      expect(connect.playerContext.name, 'Server Name');
    });

    test('取不到名字（未登录 / 失败）不缓存：退避后或登录后重试', () async {
      final requests = <String>[];
      var signedIn = false;
      final connect = ConnectProvider(
        service,
        available: () => true,
        resolveTrack: (_) async => null,
        resolveContextName: (uri) async {
          requests.add(uri);
          return signedIn ? 'Album A' : '';
        },
      );
      addTearDown(connect.dispose);
      final delay = ConnectProvider.contextNameRetryDelay;
      addTearDown(() => ConnectProvider.contextNameRetryDelay = delay);
      service.setStatus(ConnectStatus.online);
      const player = ConnectPlayerState(
        trackUri: 'spotify:track:t',
        contextUri: 'spotify:album:a',
        isPlaying: true,
      );
      service.push(withPlayer(player));
      await Future<void>.delayed(Duration.zero);
      expect(requests, ['spotify:album:a']);
      expect(connect.remoteContext.name, isEmpty);

      // Pushes during the backoff period don't repeat the request
      service.push(withPlayer(player));
      await Future<void>.delayed(Duration.zero);
      expect(requests, hasLength(1));

      // Retries right after sign-in and gets the name
      signedIn = true;
      await connect.sessionChanged();
      await Future<void>.delayed(Duration.zero);
      expect(requests, hasLength(2));
      expect(connect.remoteContext.name, 'Album A');

      // It also retries after the backoff time (another context that couldn't be
      // fetched)
      signedIn = false;
      ConnectProvider.contextNameRetryDelay = Duration.zero;
      const other = ConnectPlayerState(
        trackUri: 'spotify:track:t',
        contextUri: 'spotify:album:b',
        isPlaying: true,
      );
      service.push(withPlayer(other));
      await Future<void>.delayed(Duration.zero);
      service.push(withPlayer(other));
      await Future<void>.delayed(Duration.zero);
      expect(requests.where((u) => u == 'spotify:album:b'), hasLength(2));
    });
  });
}
