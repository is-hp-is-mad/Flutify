import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutify_app/l10n/l10n.dart';
import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/models/playlist.dart';
import 'package:flutify_app/providers/library_provider.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/services/backup/playlist_backup_service.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/theme/md3e_theme.dart';
import 'package:flutify_app/ui/screens/settings/sections/backup_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/sample_catalog.dart';

void main() {
  testWidgets('render', (tester) async {
    final manifest =
        jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    await tester.runAsync(() async {
      for (final family in manifest.cast<Map<String, dynamic>>()) {
        final loader = FontLoader(family['family'] as String);
        for (final font in (family['fonts'] as List).cast<Map>()) {
          loader.addFont(rootBundle.load(font['asset'] as String));
        }
        await loader.load();
      }
    });
    const tracks = [SampleCatalog.track1, SampleCatalog.track2];
    Map<String, Object?> pl(String id, String name, String owner, bool? open,
            {bool saved = true}) =>
        SpotifyPlaylist(
          id: id.padRight(22, '0'),
          name: name,
          ownerName: owner,
          tracks: saved ? tracks : const [],
          totalTracks: saved ? 2 : 48,
          publicAccess: open,
        ).toJson();
    SharedPreferences.setMockInitialValues({
      'sp_auth_method': 'desktop',
      'sp_dc': 'x',
      'lib_account': 'local_user',
      'sp_username': 'local_user',
      'sp_email': 'me@example.com',
      'sp_display_name': '小明',
    });
    final storage = await StorageService.init();
    final dir = Directory.systemTemp.createTempSync('zz');
    final file = File('${dir.path}/b.json')
      ..writeAsStringSync(jsonEncode([
        {
          'id': 'local_user',
          'email': '',
          'displayName': '小明',
          'isCurrentAccount': true,
          'likedTracks': [for (final t in tracks) t.toJson()],
          'playlists': [
            pl('a', '通勤路上', '小明', true),
            pl('b', '深夜写代码的时候听的很长很长很长的歌单名字', 'someone_with_a_long_name', false),
            pl('c', 'Road trip', 'Alice', null, saved: false),
            for (var i = 0; i < 9; i++) pl('m$i', 'Mix $i', 'Spotify', i.isEven),
          ],
        },
        {
          'id': 'friend',
          'email': 'friend@example.com',
          'displayName': 'Friend',
          'spDc': 'x',
          'likedTracks': [for (final t in tracks) t.toJson()],
          'playlists': [
            pl('d', '周末', 'friend', true),
            pl('e', 'Private mix', 'friend', false),
          ],
        },
      ]));
    final library = LibraryProvider(storage.library);
    final preferences = PreferencesProvider(storage.preferences);
    final service = PlaylistBackupService(
      storage.auth,
      storage.preferences,
      storage.library,
      diskFile: file,
    );
    preferences.update(preferences.prefs.copyWith(backupEnabled: true));
    final only = File('${dir.path}/own.json')
      ..writeAsStringSync(
        jsonEncode([(jsonDecode(file.readAsStringSync()) as List).first]),
      );
    final ownOnly = PlaylistBackupService(
      storage.auth,
      storage.preferences,
      storage.library,
      diskFile: only,
    );

    Future<void> shoot(String name, double width, Brightness b,
        GlassMaterial glass, String lang, PlaylistBackupService s) async {
      tester.view.physicalSize = Size(width, 1500);
      tester.view.devicePixelRatio = 1;
      final key = GlobalKey();
      final theme = MD3ETheme.build(
        b,
        AppearanceSettings(glassMaterial: glass),
        const Color(0xFF1DB954),
      );
      await tester.pumpWidget(
        MultiProvider(
          key: UniqueKey(),
          providers: [
            ChangeNotifierProvider<PreferencesProvider>.value(
              value: preferences,
            ),
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
            ChangeNotifierProvider<PlaylistBackupService>.value(value: s),
          ],
          child: RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale(lang),
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: const BackupSection(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await tester.runAsync(() async {
        final boundary = key.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: width < 500 ? 1.6 : 1);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        final text = base64Encode(data!.buffer.asUint8List());
        for (var i = 0; i < text.length; i += 3000) {
          final end = i + 3000 > text.length ? text.length : i + 3000;
          // ignore: avoid_print
          print('ZZPNG $name ${text.substring(i, end)}');
        }
      });
    }

    await shoot('narrow_light', 360, Brightness.light, GlassMaterial.liquid, 'zh', service);
    await shoot('narrow_dark_hyper', 360, Brightness.dark, GlassMaterial.hyper, 'zh', service);
    await shoot('wide_dark', 760, Brightness.dark, GlassMaterial.liquid, 'zh', service);
    await shoot('wide_light_hyper_en', 760, Brightness.light, GlassMaterial.hyper, 'en', service);
    await shoot('narrow_own_only_ja', 360, Brightness.light, GlassMaterial.liquid, 'ja', ownOnly);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
