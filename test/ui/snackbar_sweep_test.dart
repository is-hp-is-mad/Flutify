import 'dart:convert';

import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/models/playback_context.dart';
import 'package:flutify_app/models/track_playback_exception.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/main_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_spotify_api_service.dart';
import '../fakes/fake_track_audio_source.dart';
import '../fixtures/sample_catalog.dart';

/// Snackbar fallback: after a playback-failure snackbar appears at some window
/// size, drag the window across the mobile / desktop breakpoints down to the
/// minimum size. The snackbar must never overflow or throw at any size (an
/// overflow is an error in Flutter tests).
///
/// Covers the two longest snackbars: the network error with a `重试` action,
/// and the auto-pause after repeated failures with a `下一首` action.
void main() {
  const tracks = [
    SampleCatalog.track1,
    SampleCatalog.track2,
    SampleCatalog.track3,
  ];
  const mix = PlaybackContext.playlist(
    'Synthetic Mix',
    uri: 'spotify:playlist:synthetic',
  );

  /// Window size when the snackbar appears (wide desktop / desktop breakpoint /
  /// mobile).
  const startSizes = [Size(1360, 860), Size(800, 600), Size(390, 844)];

  /// Sizes the window is dragged through while the snackbar shows (both sides of
  /// each breakpoint, plus the 360×600 minimum window size).
  const resizes = [
    Size(360, 600),
    Size(799, 600),
    Size(800, 600),
    Size(1100, 700),
    Size(1440, 900),
    Size(520, 900),
    Size(360, 600),
  ];

  const scenarios = <String, TrackPlaybackFailure>{
    'network-retry': TrackPlaybackFailure.network,
    'auto-paused': TrackPlaybackFailure.unavailable,
  };

  /// A keyword from each scenario's snackbar text (used to find the message).
  const keywords = <String, String>{
    'network-retry': '加载失败',
    'auto-paused': '已暂停',
  };

  for (final fontScale in const [1.0, AppearanceSettings.maxFontScale]) {
    for (final scenario in scenarios.entries) {
      for (final start in startSizes) {
        final name =
            '${scenario.key} shown at ${start.width.toInt()}x${start.height.toInt()} '
            '(font ${(fontScale * 100).round()}%)';
        final keyword = keywords[scenario.key]!;
        testWidgets('toast survives resizing: $name', (tester) async {
          ArtworkPalette.enabled = false;
          addTearDown(tester.view.reset);
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = start;

          SharedPreferences.setMockInitialValues({});
          final storage = await StorageService.init();
          await storage.preferences.setAppearanceJson(
            jsonEncode(
              AppearanceSettings.defaults
                  .copyWith(fontScale: fontScale)
                  .toJson(),
            ),
          );

          // The network error fails only the first track; in the auto-pause scenario
          // all three tracks are unplayable
          final loader = FakeTrackAudioSource();
          final failing = scenario.value == TrackPlaybackFailure.network
              ? tracks.take(1)
              : tracks;
          for (final track in failing) {
            loader.failures[track.id] = TrackPlaybackException(
              scenario.value,
              'synthetic',
            );
          }

          await tester.pumpWidget(
            FlutifyApp(
              storageService: storage,
              audioEngine: FakeAudioPlayerService(),
              emePlayer: EmePlayer(),
              spotifyApiService: FakeSpotifyApiService(storage.auth),
              trackAudioLoader: loader,
            ),
          );
          await tester.pump(const Duration(milliseconds: 500));

          final playback = Provider.of<PlaybackProvider>(
            tester.element(find.byType(MainShell)),
            listen: false,
          );
          await playback.playTrack(
            tracks.first,
            contextQueue: tracks,
            context: mix,
          );
          for (var i = 0; i < 10; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          expect(find.byType(SnackBar), findsWidgets, reason: name);

          for (final size in resizes) {
            tester.view.physicalSize = size;
            for (var i = 0; i < 4; i++) {
              await tester.pump(const Duration(milliseconds: 100));
            }
            final at = '$name → ${size.width.toInt()}x${size.height.toInt()}';

            // The text must keep a readable width (the old code computed margins from the
            // width at show time, so narrowing the window squeezed the text to 0 width)
            final message = find
                .descendant(
                  of: find.byType(SnackBar),
                  matching: find.textContaining(keyword),
                )
                .first;
            expect(tester.getSize(message).width, greaterThan(120), reason: at);

            // The card sits fully inside the window; on the desktop layout it must also
            // sit above the 90-high player bar
            final card = tester.getRect(
              find
                  .descendant(
                    of: find.byType(SnackBar),
                    matching: find.byType(Material),
                  )
                  .first,
            );
            expect(card.left, greaterThanOrEqualTo(0), reason: at);
            expect(card.right, lessThanOrEqualTo(size.width), reason: at);
            expect(card.top, greaterThanOrEqualTo(0), reason: at);
            final floor = size.width >= 800 ? size.height - 90 : size.height;
            expect(card.bottom, lessThanOrEqualTo(floor), reason: at);
          }

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 11));
        });
      }
    }
  }
}
