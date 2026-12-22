import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/models/artist.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/theme/md3e_theme.dart';
import 'package:flutify_app/ui/navigation/app_routes.dart';
import 'package:flutify_app/ui/screens/detail/artist_detail_screen.dart';
import 'package:flutify_app/ui/screens/detail/widgets/collection_hero.dart';
import 'package:flutify_app/ui/screens/home/home_screen.dart';
import 'package:flutify_app/ui/screens/main_shell.dart';
import 'package:flutify_app/ui/screens/settings/settings_category.dart';
import 'package:flutify_app/ui/screens/settings/settings_screen.dart';
import 'package:flutify_app/ui/widgets/track_table/track_sort.dart';
import 'package:flutify_app/ui/widgets/track_table/track_table_columns.dart';
import 'package:flutify_app/ui/widgets/track_table/track_table_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_spotify_api_service.dart';
import '../fakes/fake_track_audio_source.dart';
import '../fixtures/sample_home.dart';
import '../support/open_settings.dart';

const _artist = SpotifyArtist(id: 'a1', name: 'Billie Eilish', uri: 'spotify:artist:a1');

class _Api extends FakeSpotifyApiService {
  _Api(super.storage) : super(homeFeed: SampleHome.feed);
  @override
  Future<SpotifyArtist> getArtist(String id) async => _artist;
  @override
  Future<List<SpotifyTrack>> getArtistTopTracks(String id) async => [
    for (var i = 0; i < 40; i++)
      SpotifyTrack(id: 't$i', name: 'Song number $i', artists: const [_artist]),
  ];
}

final out = Platform.environment['OUT'] ?? '/tmp/out';

Future<void> shot(WidgetTester tester, String name) async {
  // ignore: invalid_use_of_protected_member
  final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
  await tester.runAsync(() async {
    final img = await layer.toImage(Offset.zero & tester.view.physicalSize);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(data!.buffer.asUint8List());
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(() async {
    final b = TestWidgetsFlutterBinding.ensureInitialized();
    b.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => Directory.systemTemp.createTempSync('zz').path,
    );
    final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List<dynamic>;
    for (final family in manifest.cast<Map<String, dynamic>>()) {
      final loader = FontLoader(family['family'] as String);
      for (final font in (family['fonts'] as List<dynamic>).cast<Map<String, dynamic>>()) {
        loader.addFont(rootBundle.load(font['asset'] as String));
      }
      await loader.load();
    }
  });

  for (final mode in ['light', 'dark']) {
    for (final material in [GlassMaterial.hyper, GlassMaterial.values.firstWhere((m) => m != GlassMaterial.hyper)]) {
      testWidgets('pages $mode $material', (tester) async {
        final tag = '${mode}_${material.name}';
        tester.view.physicalSize = const Size(1200, 2608);
        tester.view.devicePixelRatio = 3;
        tester.view.padding = const FakeViewPadding(top: 144);
        tester.view.viewPadding = const FakeViewPadding(top: 144);
        addTearDown(tester.view.reset);
        ArtworkPalette.enabled = false;
        SharedPreferences.setMockInitialValues({});
        final storage = await StorageService.init();
        final json = AppearanceSettings.defaults.copyWith(glassMaterial: material).toJson();
        await storage.preferences.setAppearanceJson(jsonEncode(json));
        tester.platformDispatcher.platformBrightnessTestValue = mode == 'dark' ? Brightness.dark : Brightness.light;
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        await tester.pumpWidget(FlutifyApp(
          storageService: storage,
          audioEngine: FakeAudioPlayerService(),
          emePlayer: EmePlayer(),
          spotifyApiService: _Api(storage.auth),
          trackAudioLoader: FakeTrackAudioSource(),
        ));
        await settle(tester);
        await shot(tester, '${tag}_home_rest');
        final home = find.descendant(of: find.byType(HomeScreen), matching: find.byType(CustomScrollView)).first;
        await tester.drag(home, const Offset(0, -330));
        await settle(tester);
        await shot(tester, '${tag}_home');
        if (material == GlassMaterial.hyper) {
          pushSettings(tester, category: SettingsCategory.values.firstWhere((c) => c.name.toLowerCase().contains('appear')));
          await settle(tester);
          await shot(tester, '${tag}_settings_rest');
          await tester.drag(find.descendant(of: find.byType(SettingsScreen), matching: find.byType(ListView)).first, const Offset(0, -260));
          await settle(tester);
          await shot(tester, '${tag}_settings');
          Navigator.of(tester.element(find.byType(SettingsScreen))).pop();
          await settle(tester);
          AppRoutes.openArtist(tester.element(find.byType(MainShell)), _artist);
          await settle(tester);
          tester.view.physicalSize = const Size(1200, 1500);
          await settle(tester);
          for (final d in [400.0, 400.0]) {
 await tester.drag(find.descendant(of: find.byType(ArtistDetailScreen), matching: find.byType(Scrollable)).first, Offset(0, -d));
 await settle(tester);
}
          await settle(tester);
          await shot(tester, '${tag}_artist');
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 11));
      });
    }

    for (final wide in [false, true]) {
      testWidgets('collection $mode wide=$wide', (tester) async {
        tester.view.physicalSize = wide ? const Size(2200, 1400) : const Size(1200, 2608);
        tester.view.devicePixelRatio = wide ? 2 : 3;
        if (!wide) tester.view.padding = const FakeViewPadding(top: 144);
        addTearDown(tester.view.reset);
        ArtworkPalette.enabled = false;
        const columns = TrackTableColumns(compact: false, artist: true, album: true, addedAt: true);
        await tester.pumpWidget(MaterialApp(
          theme: MD3ETheme.build(mode == 'dark' ? Brightness.dark : Brightness.light,
            const AppearanceSettings(glassMaterial: GlassMaterial.hyper), const Color(0xFF1ED760)),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('zh'),
          home: Scaffold(
            body: CollectionTintScope(
              imageUrl: '',
              fallback: const Color(0xFF7A4A58),
              child: CustomScrollView(slivers: [
                const CollectionHero(typeLabel: '歌单', title: '测试歌单', imageUrl: ''),
                const SliverToBoxAdapter(child: SizedBox(height: 60)),
                if (wide)
                  TrackTableHeader(columns: columns, sort: const TrackSort(TrackSortKey.title), onSort: (_) {}),
                SliverList.builder(
                  itemCount: 60,
                  itemBuilder: (_, i) => Container(
                    height: 56,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    alignment: Alignment.centerLeft,
                    child: Row(children: [
                      Container(width: 44, height: 44, color: Colors.primaries[i % 18]),
                      const SizedBox(width: 12),
                      Expanded(child: Text('第 $i 首歌曲 Track name', style: const TextStyle(fontSize: 16))),
                      const Expanded(child: Text('歌手 Artist', style: TextStyle(fontSize: 16))),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        ));
        await settle(tester);
        await tester.drag(find.byType(CustomScrollView), Offset(0, wide ? -560 : -640));
        await settle(tester);
        await shot(tester, '${mode}_collection_${wide ? 'wide' : 'narrow'}');
      });
    }
  }
}
