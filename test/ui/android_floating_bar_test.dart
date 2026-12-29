import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/models/playback_context.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/appearance_provider.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/spotify_api_service.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/main_shell.dart';
import 'package:flutify_app/ui/screens/player/full_player_sheet.dart';
import 'package:flutify_app/ui/screens/player/player_expansion.dart';
import 'package:flutify_app/ui/shell/mobile/android_floating_bar.dart';
import 'package:flutify_app/ui/shell/mobile/mobile_bottom_bar.dart';
import 'package:flutify_app/ui/widgets/mini_player.dart';
import 'package:flutify_app/ui/widgets/player_controls.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_glass/hyper_ui.dart' show HyperBottomBar;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_track_audio_source.dart';

/// Shared floating bottom bar: scrolling, tap targets and player transitions.
void main() {
  const tracks = [
    SpotifyTrack(id: 'synthetic-1', name: 'Synthetic One', durationMs: 180000),
    SpotifyTrack(id: 'synthetic-2', name: 'Synthetic Two', durationMs: 200000),
  ];

  // The platform override must be reset before the test body ends, or the
  // framework reports an unrestored debug variable
  void shellTest(String description, Future<void> Function(WidgetTester) body) {
    testWidgets(description, (tester) async {
      try {
        await body(tester);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> pumpShell(
    WidgetTester tester, {
    TargetPlatform platform = TargetPlatform.android,
    bool playing = true,
    GlassMaterial material = GlassMaterial.hyper,
  }) async {
    debugDefaultTargetPlatformOverride = platform;
    if (material == GlassMaterial.native) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform_views,
        (call) async => null,
      );
    }
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    tester.view.padding = const FakeViewPadding(bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(bottom: 34);
    addTearDown(tester.view.reset);
    ArtworkPalette.enabled = false;

    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    await tester.pumpWidget(
      FlutifyApp(
        storageService: storage,
        audioEngine: FakeAudioPlayerService(),
        emePlayer: EmePlayer(),
        spotifyApiService: SpotifyApiService(storage.auth),
        trackAudioLoader: FakeTrackAudioSource(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    final shell = tester.element(find.byType(MainShell));
    final appearance = shell.read<AppearanceProvider>();
    appearance.update(appearance.settings.copyWith(glassMaterial: material));
    await tester.pump();
    if (playing) {
      await shell.read<PlaybackProvider>().playTrack(
        tracks.first,
        contextQueue: tracks,
        context: const PlaybackContext.playlist(
          'Synthetic Mix',
          uri: 'spotify:playlist:synthetic',
        ),
      );
    }
    await settle(tester);
  }

  FloatingBarFold fold(WidgetTester tester) =>
      tester.widget<MobileBottomBar>(find.byType(MobileBottomBar)).fold!;

  Rect rectOf(WidgetTester tester, String key) =>
      tester.getRect(find.byKey(ValueKey(key)));

  // The spring settles within tolerance of the target, not exactly on it
  void expectRect(Rect actual, Rect expected) {
    for (final (a, e) in [
      (actual.left, expected.left),
      (actual.top, expected.top),
      (actual.right, expected.right),
      (actual.bottom, expected.bottom),
    ]) {
      expect(a, closeTo(e, 0.5), reason: '$actual vs $expected');
    }
  }

  Finder heart() => find.descendant(
    of: find.byType(MiniPlayer),
    matching: find.byType(LikeButton),
  );

  shellTest('展开：左右留 16，播放器 56 高在导航 64 高之上，间隔 8', (tester) async {
    await pumpShell(tester);
    expect(find.byType(AndroidFloatingBar), findsOneWidget);
    expect(find.byType(HyperBottomBar), findsNothing);

    final nav = rectOf(tester, 'floating-bar-nav');
    expect(
      nav,
      const Rect.fromLTRB(16, 844 - 34 - 12 - 64, 390 - 16, 844 - 46),
    );
    final player = rectOf(tester, 'floating-bar-player');
    expect(player.left, 16);
    expect(player.right, 374);
    expect(player.height, 56);
    expect(nav.top - player.bottom, 8);
    expect(
      tester.getRect(
        find.byKey(const ValueKey('mini-player-expansion-source')),
      ),
      player,
    );
    for (final label in ['主页', '搜索', '音乐库']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(heart(), findsOneWidget);
    expect(find.byKey(const ValueKey('floating-bar-search')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  shellTest('往下滚动收起成两枚圆钮，播放器下沉到中间；往回滚沿原路展开', (tester) async {
    await pumpShell(tester);
    final open = rectOf(tester, 'floating-bar-nav');

    fold(tester).value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    // Midway: the pill is narrowing and the round search button has already
    // split off
    final moving = rectOf(tester, 'floating-bar-nav');
    expect(moving.width, inExclusiveRange(56, open.width));
    expect(find.byKey(const ValueKey('floating-bar-search')), findsOneWidget);

    await settle(tester);
    final left = rectOf(tester, 'floating-bar-nav');
    final search = rectOf(tester, 'floating-bar-search');
    final player = rectOf(tester, 'floating-bar-player');
    expectRect(left, const Rect.fromLTWH(16, 844 - 46 - 56, 56, 56));
    expectRect(
      search,
      const Rect.fromLTWH(390 - 16 - 56, 844 - 46 - 56, 56, 56),
    );
    expectRect(
      player,
      Rect.fromLTRB(left.right + 8, left.top, search.left - 8, left.bottom),
    );
    // Labels, heart and progress line collapse; the current tab icon and play
    // button stay
    expect(find.text('主页'), findsNothing);
    expect(heart(), findsNothing);
    expect(find.byIcon(Icons.home_filled), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(MiniPlayer),
        matching: find.byType(PlayPauseButton),
      ),
      findsOneWidget,
    );

    fold(tester).value = false;
    await settle(tester);
    expectRect(rectOf(tester, 'floating-bar-nav'), open);
    expect(find.byKey(const ValueKey('floating-bar-search')), findsNothing);
    expect(heart(), findsOneWidget);
    expect(find.text('主页'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  shellTest('收起后点左钮展开，点搜索钮切到搜索并展开', (tester) async {
    await pumpShell(tester);
    fold(tester).value = true;
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('floating-bar-expand')));
    await settle(tester);
    expect(fold(tester).value, isFalse);
    expect(find.text('音乐库'), findsOneWidget);

    fold(tester).value = true;
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('floating-bar-search')));
    await settle(tester);
    expect(
      tester
          .widget<MobileBottomBar>(find.byType(MobileBottomBar))
          .selectedIndex,
      1,
    );
    expect(fold(tester).value, isFalse);

    // When collapsed on the search page, the left button is still the last
    // non-search tab
    fold(tester).value = true;
    await settle(tester);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('floating-bar-nav')),
        matching: find.byIcon(Icons.home_outlined),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  shellTest('点按与横向拖动切换 Tab，胶囊移动时浮起并回弹落位', (tester) async {
    await pumpShell(tester);
    int selected() => tester
        .widget<MobileBottomBar>(find.byType(MobileBottomBar))
        .selectedIndex;

    await tester.tap(find.byKey(const ValueKey('floating-bar-tab-2')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(selected(), 2);
    // While moving: the capsule lifts and the lens (magnification + edge
    // highlight) appears
    expect(find.byKey(const ValueKey('floating-bar-lens')), findsOneWidget);
    await settle(tester);
    expect(find.byKey(const ValueKey('floating-bar-lens')), findsNothing);

    final nav = rectOf(tester, 'floating-bar-nav');
    final gesture = await tester.startGesture(
      nav.centerRight - const Offset(40, 0),
    );
    await gesture.moveBy(const Offset(-40, 0));
    await gesture.moveBy(const Offset(-200, 0));
    // The first frame only records the spring's start time
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byKey(const ValueKey('floating-bar-lens')), findsOneWidget);
    await gesture.up();
    await settle(tester);
    expect(selected(), 0);
    expect(tester.takeException(), isNull);
  });

  shellTest('没有曲目时只有导航药丸', (tester) async {
    await pumpShell(tester, playing: false);
    expect(find.byKey(const ValueKey('floating-bar-player')), findsNothing);
    expect(
      tester.getSize(find.byType(AndroidFloatingBar)).height,
      34 + 12 + 64,
    );
  });

  shellTest('系统字体调大时胶囊里的歌名和艺人不出胶囊', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpShell(tester);
    expect(tester.takeException(), isNull);

    final player = rectOf(tester, 'floating-bar-player');
    final texts = find.descendant(
      of: find.byKey(const ValueKey('floating-bar-player')),
      matching: find.byType(RichText),
    );
    expect(texts, findsWidgets);
    for (final e in texts.evaluate()) {
      final r = tester.getRect(find.byWidget(e.widget).first);
      expect(r.bottom, lessThanOrEqualTo(player.bottom + 0.5), reason: '$r');
      expect(r.top, greaterThanOrEqualTo(player.top - 0.5), reason: '$r');
    }
  });

  shellTest('iOS 首次播放时音乐条弹出，切歌时保持原位', (tester) async {
    await pumpShell(tester, platform: TargetPlatform.iOS, playing: false);
    final playback = tester
        .element(find.byType(MainShell))
        .read<PlaybackProvider>();
    final entrance = find.byKey(const ValueKey('floating-bar-entrance'));
    expect(entrance, findsNothing);
    await playback.playTrack(tracks.first, contextQueue: tracks);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.widget<Opacity>(entrance).opacity, inExclusiveRange(0, 1));
    await settle(tester);
    expect(tester.widget<Opacity>(entrance).opacity, 1);
    await playback.playTrack(tracks.last, contextQueue: tracks);
    await tester.pump();
    expect(tester.widget<Opacity>(entrance).opacity, 1);
    await settle(tester);
    expect(tester.takeException(), isNull);
  });

  for (final material in const [
    GlassMaterial.liquid,
    GlassMaterial.hyper,
    GlassMaterial.native,
  ]) {
    shellTest('iOS $material 上滑页面收起，轻点左钮或回到顶部展开', (tester) async {
      await pumpShell(tester, platform: TargetPlatform.iOS, material: material);
      final open = rectOf(tester, 'floating-bar-player');
      final page = tester.element(find.byType(CustomScrollView).first);
      void scroll(double pixels) {
        ScrollUpdateNotification(
          metrics: FixedScrollMetrics(
            minScrollExtent: 0,
            maxScrollExtent: 600,
            pixels: pixels,
            viewportDimension: 844,
            axisDirection: AxisDirection.down,
            devicePixelRatio: 1,
          ),
          scrollDelta: pixels == 0 ? -80 : 80,
          context: page,
        ).dispatch(page);
      }

      final navGlass = find.descendant(
        of: find.byKey(const ValueKey('floating-bar-nav')),
        matching: find.byType(UiKitView),
      );
      final glass = material == GlassMaterial.native
          ? tester.state(navGlass)
          : null;
      scroll(80);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(rectOf(tester, 'floating-bar-player').width, lessThan(open.width));
      if (glass != null) expect(tester.state(navGlass), same(glass));
      await settle(tester);
      expect(heart(), findsNothing);
      expectRect(
        rectOf(tester, 'mini-player-expansion-source'),
        const Rect.fromLTWH(80, 742, 230, 56),
      );
      await tester.tap(find.byKey(const ValueKey('floating-bar-expand')));
      await settle(tester);
      expectRect(rectOf(tester, 'floating-bar-player'), open);
      expect(heart(), findsOneWidget);
      fold(tester).value = true;
      await settle(tester);
      scroll(0);
      await settle(tester);
      expectRect(rectOf(tester, 'floating-bar-player'), open);
      expect(tester.takeException(), isNull);
    });
  }

  shellTest('iOS 缩小后从音乐条拖开播放页，回落到原位置', (tester) async {
    await pumpShell(
      tester,
      platform: TargetPlatform.iOS,
      material: GlassMaterial.native,
    );
    fold(tester).value = true;
    await settle(tester);
    final bar = rectOf(tester, 'mini-player-expansion-source');
    final artwork = tester.getRect(find.byType(PlayerArtworkHero));
    final drag = await tester.startGesture(bar.center);
    await drag.moveBy(const Offset(0, -30));
    await tester.pump(const Duration(milliseconds: 16));
    await drag.moveBy(const Offset(0, -30));
    await tester.pump(const Duration(milliseconds: 16));
    await drag.moveBy(const Offset(0, -230));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump();
    final transition = tester.widget<PlayerExpansionTransition>(
      find.byType(PlayerExpansionTransition),
    );
    expectRect(transition.origin!.bounds, bar);
    expect(transition.animation.value, inExclusiveRange(0.25, 0.6));
    final progress = transition.animation.value;
    final flight = rectOf(tester, 'player-artwork-flight');
    final sheet = tester.state(find.byType(FullPlayerSheet));
    await drag.up();
    await settle(tester);
    expect(tester.state(find.byType(FullPlayerSheet)), same(sheet));
    final target = tester.getRect(find.byType(PlayerArtworkHero));
    expectRect(flight, Rect.lerp(artwork, target, progress)!);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byType(FullPlayerSheet), findsNothing);
    expectRect(rectOf(tester, 'mini-player-expansion-source'), bar);
    expect(tester.takeException(), isNull);
  });

  shellTest('iOS 短拉或取消后可再次点开播放器', (tester) async {
    await pumpShell(tester, platform: TargetPlatform.iOS);
    final bar = rectOf(tester, 'mini-player-expansion-source');
    for (final cancel in [false, true]) {
      final drag = await tester.startGesture(bar.center);
      await drag.moveBy(const Offset(0, -30));
      await drag.moveBy(Offset(0, cancel ? -340 : -50));
      await tester.pump();
      expect(find.byType(PlayerExpansionTransition), findsOneWidget);
      if (cancel) {
        await drag.cancel();
      } else {
        await drag.up();
      }
      await settle(tester);
      expect(find.byType(FullPlayerSheet), findsNothing);
      expectRect(rectOf(tester, 'mini-player-expansion-source'), bar);
    }
    await tester.tapAt(bar.center);
    await settle(tester);
    expect(find.byType(FullPlayerSheet), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  shellTest('iOS 减弱动效时立即收起、展开和关闭', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpShell(tester, platform: TargetPlatform.iOS);
    fold(tester).value = true;
    await tester.pump();
    expect(rectOf(tester, 'floating-bar-player').width, 230);
    await tester.tap(find.byType(MiniPlayer));
    await tester.pump();
    await tester.pump();
    expect(find.byType(FullPlayerSheet), findsOneWidget);
    expect(find.byKey(const ValueKey('player-artwork-flight')), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byType(FullPlayerSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  shellTest('iOS 关闭上滑缩小后保持双层底栏', (tester) async {
    await pumpShell(tester, platform: TargetPlatform.iOS);
    final provider = tester
        .element(find.byType(MainShell))
        .read<AppearanceProvider>();
    provider.update(provider.settings.copyWith(collapseMiniPlayer: false));
    await settle(tester);
    expect(find.byType(AndroidFloatingBar), findsNothing);
    expect(find.byType(HyperBottomBar), findsOneWidget);
    expect(
      tester.widget<MobileBottomBar>(find.byType(MobileBottomBar)).fold,
      isNull,
    );
  });

  for (final platform in [
    TargetPlatform.windows,
    TargetPlatform.macOS,
    TargetPlatform.linux,
  ]) {
    shellTest('$platform 窄窗口与 Android 对齐：使用悬浮底栏、滚动收放与 Tab 动画', (tester) async {
      await pumpShell(tester, platform: platform);
      expect(find.byType(AndroidFloatingBar), findsOneWidget);
      expect(find.byType(HyperBottomBar), findsNothing);

      final openNav = rectOf(tester, 'floating-bar-nav');
      fold(tester).value = true;
      await settle(tester);
      expectRect(
        rectOf(tester, 'floating-bar-nav'),
        const Rect.fromLTWH(16, 844 - 46 - 56, 56, 56),
      );
      expect(find.byKey(const ValueKey('floating-bar-search')), findsOneWidget);

      fold(tester).value = false;
      await settle(tester);
      expectRect(rectOf(tester, 'floating-bar-nav'), openNav);

      await tester.tap(find.byKey(const ValueKey('floating-bar-tab-2')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byKey(const ValueKey('floating-bar-lens')), findsOneWidget);
      await settle(tester);
      expect(find.byKey(const ValueKey('floating-bar-lens')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('桌面鼠标滚轮多次小步向下滚动也能累积触发收起，回到顶部展开', (tester) async {
    final fold = FloatingBarFold();
    addTearDown(fold.dispose);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: NotificationListener<ScrollNotification>(
          onNotification: fold.handle,
          child: ListView.builder(
            controller: controller,
            itemCount: 100,
            itemBuilder: (_, i) => SizedBox(height: 60, child: Text('$i')),
          ),
        ),
      ),
    );
    final center = tester.getCenter(find.byType(ListView));
    for (var i = 0; i < 3; i++) {
      tester.binding.handlePointerEvent(
        PointerScrollEvent(position: center, scrollDelta: const Offset(0, 15)),
      );
      await tester.pump();
    }
    expect(fold.value, isTrue);

    controller.jumpTo(0);
    await tester.pump();
    expect(fold.value, isFalse);
  });

  testWidgets('滚动驱动收放：往下读收起，往回滚保持收起，回到顶部才展开', (tester) async {
    final fold = FloatingBarFold();
    addTearDown(fold.dispose);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: NotificationListener<ScrollNotification>(
          onNotification: fold.handle,
          child: ListView.builder(
            controller: controller,
            itemCount: 100,
            itemBuilder: (_, i) => SizedBox(height: 60, child: Text('$i')),
          ),
        ),
      ),
    );
    await tester.drag(find.byType(ListView), const Offset(0, -10));
    await tester.pump();
    expect(fold.value, isFalse, reason: '抖动不收起');
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pump();
    expect(fold.value, isTrue);
    await tester.drag(find.byType(ListView), const Offset(0, 100));
    await tester.pump();
    expect(fold.value, isTrue, reason: '往回滚但没到顶，保持收起');
    controller.jumpTo(0);
    await tester.pump();
    expect(fold.value, isFalse);
  });

  testWidgets('惯性滚动中手动展开，这次滚动不再收回去；下一次往下滚才收起', (tester) async {
    final fold = FloatingBarFold();
    addTearDown(fold.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: NotificationListener<ScrollNotification>(
          onNotification: fold.handle,
          child: ListView.builder(
            itemCount: 500,
            itemBuilder: (_, i) => SizedBox(height: 60, child: Text('$i')),
          ),
        ),
      ),
    );
    await tester.fling(find.byType(ListView), const Offset(0, -400), 4000);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(fold.value, isTrue);

    fold.expand();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(fold.value, isFalse, reason: '惯性还在走，但不再收起');
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pump();
    expect(fold.value, isTrue);
  });
}
