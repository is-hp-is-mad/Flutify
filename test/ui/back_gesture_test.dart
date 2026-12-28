import 'dart:async';
import 'dart:convert';

import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/models/album.dart';
import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/models/artist.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/theme/back_gesture_transitions.dart';
import 'package:flutify_app/ui/navigation/app_routes.dart';
import 'package:flutify_app/ui/screens/detail/album_detail_screen.dart';
import 'package:flutify_app/ui/screens/home/home_screen.dart';
import 'package:flutify_app/ui/screens/main_shell.dart';
import 'package:flutify_app/ui/screens/player/full_player_sheet.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_spotify_api_service.dart';
import '../fakes/fake_track_audio_source.dart';

Future<void> _settle(WidgetTester tester) async {
  // Playback animates continuously, so pumpAndSettle cannot be used.
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The messages Android's engine sends for a back gesture.
Future<void> _back(WidgetTester tester, String method, [double? progress]) =>
    tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'flutter/backgesture',
      const StandardMethodCodec().encodeMethodCall(
        MethodCall(
          method,
          progress == null
              ? null
              : {
                  'touchOffset': <double>[progress * 300, 400],
                  'progress': progress,
                  'swipeEdge': 0,
                },
        ),
      ),
      (_) {},
    );

Future<void> _drag(WidgetTester tester) async {
  await _back(tester, 'startBackGesture', 0);
  await tester.pump();
  for (final p in [0.2, 0.4, 0.6]) {
    await _back(tester, 'updateBackGestureProgress', p);
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<void> _pumpApp(WidgetTester tester, GlassMaterial material) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.android;
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final paletteEnabled = ArtworkPalette.enabled;
  ArtworkPalette.enabled = false;
  addTearDown(() => ArtworkPalette.enabled = paletteEnabled);
  SharedPreferences.setMockInitialValues({
    'ui_appearance': jsonEncode(
      AppearanceSettings.defaults.copyWith(glassMaterial: material).toJson(),
    ),
  });
  final storage = await StorageService.init();
  final audio = FakeAudioPlayerService();
  await tester.pumpWidget(
    FlutifyApp(
      storageService: storage,
      audioEngine: audio,
      emePlayer: EmePlayer(),
      spotifyApiService: FakeSpotifyApiService(storage.auth),
      trackAudioLoader: FakeTrackAudioSource(),
    ),
  );
  await _settle(tester);
  final context = tester.element(find.byType(MainShell));
  await context.read<PlaybackProvider>().playTrack(
    const SpotifyTrack(
      id: 'track',
      name: 'Track',
      durationMs: 180000,
      artists: [SpotifyArtist(id: 'artist', name: 'Artist')],
      album: SpotifyAlbum(id: 'album', name: 'Album'),
    ),
  );
  audio.stateController.add(PlayerState(true, ProcessingState.ready));
  AppRoutes.openAlbum(context, const SpotifyAlbum(id: 'page', name: 'Page'));
  await _settle(tester);
  expect(find.byType(AlbumDetailScreen), findsOneWidget);
}

Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 10));
  debugDefaultTargetPlatformOverride = null;
}

void main() {
  for (final material in [GlassMaterial.liquid, GlassMaterial.hyper]) {
    group(material.name, () {
      testWidgets('手指移动时页面跟着走，下面一页已经看得见；松开后返回', (tester) async {
        await _pumpApp(tester, material);
        expect(find.byType(HomeScreen), findsNothing);
        final before = tester.getRect(find.byType(AlbumDetailScreen));
        await _drag(tester);
        final during = tester.getRect(find.byType(AlbumDetailScreen));
        expect(during.left, greaterThan(before.left));
        expect(find.byType(HomeScreen), findsOneWidget);
        await _back(tester, 'commitBackGesture');
        await _settle(tester);
        expect(find.byType(AlbumDetailScreen), findsNothing);
        expect(find.byType(HomeScreen), findsOneWidget);
        await _finish(tester);
      });

      testWidgets('中途放弃就平滑回到原位，之后还能正常返回', (tester) async {
        await _pumpApp(tester, material);
        final before = tester.getRect(find.byType(AlbumDetailScreen));
        await _drag(tester);
        await _back(tester, 'cancelBackGesture');
        await tester.pump(const Duration(milliseconds: 60));
        // Still visible below while this page moves back
        expect(find.byType(HomeScreen), findsOneWidget);
        await _settle(tester);
        expect(tester.getRect(find.byType(AlbumDetailScreen)), before);
        expect(find.byType(HomeScreen), findsNothing);
        await _drag(tester);
        await _back(tester, 'commitBackGesture');
        await _settle(tester);
        expect(find.byType(AlbumDetailScreen), findsNothing);
        await _finish(tester);
      });

      testWidgets('播放页盖着时只收起播放页，底下的页面不动', (tester) async {
        await _pumpApp(tester, material);
        unawaited(FullPlayerSheet.show(tester.element(find.byType(MainShell))));
        await _settle(tester);
        await _drag(tester);
        expect(find.byType(FullPlayerSheet), findsOneWidget);
        await _back(tester, 'cancelBackGesture');
        await _settle(tester);
        expect(find.byType(FullPlayerSheet), findsOneWidget);
        await _drag(tester);
        await _back(tester, 'commitBackGesture');
        await _settle(tester);
        await _settle(tester);
        expect(find.byType(FullPlayerSheet), findsNothing);
        expect(find.byType(AlbumDetailScreen), findsOneWidget);
        await _finish(tester);
      });
    });
  }

  testWidgets('关掉开关后页面不跟手，松开仍然返回', (tester) async {
    BackGesturePreview.enabled = false;
    addTearDown(() => BackGesturePreview.enabled = true);
    await _pumpApp(tester, GlassMaterial.hyper);
    final before = tester.getRect(find.byType(AlbumDetailScreen));
    await _drag(tester);
    expect(tester.getRect(find.byType(AlbumDetailScreen)), before);
    await _back(tester, 'commitBackGesture');
    await _settle(tester);
    expect(find.byType(AlbumDetailScreen), findsNothing);
    await _finish(tester);
  });

  testWidgets('别的标签页里打开的页面不会被误关', (tester) async {
    await _pumpApp(tester, GlassMaterial.liquid);
    final shell = tester.element(find.byType(MainShell));
    await tester.tap(find.byIcon(Icons.search_rounded).last);
    await _settle(tester);
    expect(
      BackGesturePreview.nestedNavigatorAccepts!(
        AppRoutes.contentNavigator!()!,
      ),
      isTrue,
    );
    await _drag(tester);
    await _back(tester, 'commitBackGesture');
    await _settle(tester);
    expect(shell.mounted, isTrue);
    expect(find.byType(AlbumDetailScreen, skipOffstage: false), findsOneWidget);
    await _finish(tester);
  });
}
