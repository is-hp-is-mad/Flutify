import 'package:flutify_app/l10n/l10n.dart';
import 'package:flutify_app/models/app_preferences.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/settings/sections/lyrics_section.dart';
import 'package:flutify_app/ui/screens/settings/widgets/lyrics_particles_tile.dart';
import 'package:flutify_app/ui/screens/settings/widgets/lyrics_source_order_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<PreferencesProvider> settingsHost(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    final prefs = PreferencesProvider(storage.preferences);
    addTearDown(prefs.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: prefs,
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: SingleChildScrollView(child: LyricsSection()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return prefs;
  }

  List<String> shownOrder(WidgetTester tester) {
    // The first Text in a row is the index and the second is the source name;
    // sorting by vertical position gives the current display order.
    final names = {
      'AMLL TTML': LyricsSource.amllTtml,
      'Spotify': LyricsSource.spotify,
      'QQ 音乐': LyricsSource.qqMusic,
      '网易云音乐': LyricsSource.netease,
      'LRCLIB': LyricsSource.lrclib,
    };
    final rows = <(String, double)>[];
    for (final entry in names.entries) {
      final match = find.descendant(
        of: find.byType(LyricsSourceOrderTile),
        matching: find.text(entry.key),
      );
      if (match.evaluate().isNotEmpty) {
        rows.add((entry.key, tester.getTopLeft(match).dy));
      }
    }
    rows.sort((a, b) => a.$2.compareTo(b.$2));
    return [for (final r in rows) r.$1];
  }

  testWidgets(
    'master switch defaults OFF, hides rich sub-controls & AMLL TTML, and preserves AMLL slot on reorder',
    (tester) async {
      final prefs = await settingsHost(tester);
      expect(prefs.prefs.richLyricsEnabled, isFalse);

      // Master switch is visible at the top; rich sub-controls & AMLL mirror are hidden.
      expect(find.text('Apple Music 逐句 / 逐字歌词'), findsOneWidget);
      expect(find.text('逐字卡拉 OK 与富动效'), findsNothing);
      expect(find.text('优先获取逐字富歌词'), findsNothing);
      expect(find.text('自动显示发音与罗马音'), findsNothing);
      expect(find.text('AMLL TTML 镜像地址'), findsNothing);

      await tester.ensureVisible(find.byType(LyricsSourceOrderTile));
      await tester.pumpAndSettle();
      expect(shownOrder(tester), ['Spotify', 'QQ 音乐', '网易云音乐', 'LRCLIB']);
      expect(find.text('AMLL TTML'), findsNothing);

      // Reorder while OFF: drag LRCLIB to top -> preserves AMLL TTML at its slot (index 1).
      final handles = find.byIcon(Icons.drag_handle_rounded);
      expect(handles, findsNWidgets(4));
      final gesture = await tester.startGesture(tester.getCenter(handles.last));
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveBy(const Offset(0, -80));
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveBy(const Offset(0, -80));
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveBy(const Offset(0, -80));
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(shownOrder(tester), ['LRCLIB', 'Spotify', 'QQ 音乐', '网易云音乐']);
      expect(prefs.prefs.lyricsSourceOrder, [
        LyricsSource.lrclib,
        LyricsSource.amllTtml,
        LyricsSource.spotify,
        LyricsSource.qqMusic,
        LyricsSource.netease,
      ]);

      // Toggle master switch ON -> rich sub-controls & AMLL TTML appear with preserved slot!
      final masterSwitch = find.text('Apple Music 逐句 / 逐字歌词');
      await tester.ensureVisible(masterSwitch);
      await tester.pumpAndSettle();
      await tester.tap(masterSwitch);
      await tester.pumpAndSettle();

      expect(prefs.prefs.richLyricsEnabled, isTrue);
      expect(find.text('逐字卡拉 OK 与富动效'), findsOneWidget);
      expect(find.text('优先获取逐字富歌词'), findsOneWidget);
      expect(find.text('自动显示发音与罗马音'), findsOneWidget);
      await tester.ensureVisible(find.byType(LyricsSourceOrderTile));
      await tester.pumpAndSettle();
      expect(shownOrder(tester), [
        'LRCLIB',
        'AMLL TTML',
        'Spotify',
        'QQ 音乐',
        '网易云音乐',
      ]);
      expect(find.text('AMLL TTML 镜像地址'), findsOneWidget);

      // Toggle master switch back OFF -> hides rich sub-controls & AMLL TTML cleanly.
      await tester.ensureVisible(masterSwitch);
      await tester.pumpAndSettle();
      await tester.tap(masterSwitch);
      await tester.pumpAndSettle();
      expect(prefs.prefs.richLyricsEnabled, isFalse);
      expect(find.text('逐字卡拉 OK 与富动效'), findsNothing);
      expect(find.text('AMLL TTML'), findsNothing);
      expect(find.text('AMLL TTML 镜像地址'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'settings lists all 5 sources in default order when rich lyrics is ON',
    (tester) async {
      final prefs = await settingsHost(tester);
      prefs.update(prefs.prefs.copyWith(richLyricsEnabled: true));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(LyricsSourceOrderTile));
      await tester.pumpAndSettle();
      expect(shownOrder(tester), [
        'Spotify',
        'AMLL TTML',
        'QQ 音乐',
        '网易云音乐',
        'LRCLIB',
      ]);
    },
  );

  testWidgets('dragging a handle reorders sources and persists the order', (
    tester,
  ) async {
    final prefs = await settingsHost(tester);
    prefs.update(prefs.prefs.copyWith(richLyricsEnabled: true));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(LyricsSourceOrderTile));
    await tester.pumpAndSettle();

    final handles = find.byIcon(Icons.drag_handle_rounded);
    expect(handles, findsNWidgets(5));
    // Drag the last item (LRCLIB) to the top
    final gesture = await tester.startGesture(tester.getCenter(handles.last));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(0, -80));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(0, -80));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(0, -80));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(0, -80));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(prefs.prefs.lyricsSourceOrder, [
      LyricsSource.lrclib,
      LyricsSource.spotify,
      LyricsSource.amllTtml,
      LyricsSource.qqMusic,
      LyricsSource.netease,
    ]);
    expect(shownOrder(tester), [
      'LRCLIB',
      'Spotify',
      'AMLL TTML',
      'QQ 音乐',
      '网易云音乐',
    ]);

    final restored = PreferencesProvider(
      (await StorageService.init()).preferences,
    );
    addTearDown(restored.dispose);
    expect(restored.prefs.lyricsSourceOrder, prefs.prefs.lyricsSourceOrder);
    expect(tester.takeException(), isNull);
  });

  testWidgets('LRCLIB row explains it is off when completion is disabled', (
    tester,
  ) async {
    final prefs = await settingsHost(tester);
    prefs.update(prefs.prefs.copyWith(lyricsFallback: false));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(LyricsSourceOrderTile));
    await tester.pumpAndSettle();
    expect(find.text('已在「补全歌词」中关闭'), findsOneWidget);
    prefs.update(prefs.prefs.copyWith(lyricsFallback: true));
    await tester.pumpAndSettle();
    expect(find.text('已在「补全歌词」中关闭'), findsNothing);
  });

  testWidgets(
    'rich lyrics switches and AMLL mirror URL dialog persist cleanly',
    (tester) async {
      final prefs = await settingsHost(tester);
      await tester.tap(find.text('Apple Music 逐句 / 逐字歌词'));
      await tester.pumpAndSettle();

      expect(prefs.prefs.richLyricsEnabled, isTrue);
      expect(prefs.prefs.lyricsKaraoke, isTrue);
      expect(prefs.prefs.lyricsPreferRich, isTrue);
      expect(prefs.prefs.lyricsAutoPronunciation, isFalse);

      final particles = find.byType(LyricsParticlesTile);
      await tester.ensureVisible(particles);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: particles, matching: find.text('雪花')),
      );
      await tester.pumpAndSettle();
      expect(prefs.prefs.lyricsParticles.kind, LyricsParticleKind.snow);
      final slider = find.descendant(
        of: particles,
        matching: find.byType(Slider),
      );
      await tester.drag(slider, const Offset(-900, 0));
      await tester.pumpAndSettle();
      expect(prefs.prefs.lyricsParticles.visible, isFalse);
      expect(prefs.prefs.lyricsParticles.kind, LyricsParticleKind.snow);
      expect(find.text('雪花'), findsNothing);

      await tester.ensureVisible(find.text('逐字卡拉 OK 与富动效'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('逐字卡拉 OK 与富动效'));
      await tester.pumpAndSettle();
      expect(prefs.prefs.lyricsKaraoke, isFalse);
      expect(particles, findsNothing);

      await tester.tap(find.text('优先获取逐字富歌词'));
      await tester.pumpAndSettle();
      expect(prefs.prefs.lyricsPreferRich, isFalse);

      await tester.tap(find.text('自动显示发音与罗马音'));
      await tester.pumpAndSettle();
      expect(prefs.prefs.lyricsAutoPronunciation, isTrue);

      final mirrorTile = find.text('AMLL TTML 镜像地址');
      await tester.ensureVisible(mirrorTile);
      await tester.pumpAndSettle();
      await tester.tap(mirrorTile);
      await tester.pumpAndSettle();

      final field = find.byKey(const ValueKey('amll-mirror-url-field'));
      await tester.enterText(field, 'file:///bad');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.textContaining('http://'), findsOneWidget);
      expect(prefs.prefs.amllMirrorUrl, '');

      await tester.enterText(
        field,
        'https://cdn.jsdelivr.net/gh/amll-dev/amll-ttml-db@main',
      );
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(
        prefs.prefs.amllMirrorUrl,
        'https://cdn.jsdelivr.net/gh/amll-dev/amll-ttml-db@main',
      );
    },
  );
}
