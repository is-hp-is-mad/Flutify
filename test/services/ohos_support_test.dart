import 'package:flutify_app/core/platform/flutify_platform.dart';
import 'package:flutify_app/core/utils/local_device_name.dart';
import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/services/audio/audio_engine.dart';
import 'package:flutify_app/services/auth/auth_constants.dart';
import 'package:flutify_app/services/deep_link/spotify_link_handler.dart';
import 'package:flutify_app/services/display/ohos_display_service.dart';
import 'package:flutify_app/services/eme/unsupported_drm_audio_engine.dart';
import 'package:flutify_app/services/media_controls/ohos_media_controls.dart';
import 'package:flutify_app/services/media_controls/system_media_controls.dart';
import 'package:flutify_app/services/network/system_proxy.dart';
import 'package:flutify_app/services/screen_awake/screen_awake.dart';
import 'package:flutify_app/ui/shell/ohos/ohos_cover_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    FlutifyPlatform.debugIsOhosOverride = null;
    SystemProxyReader.ohosSettingsReader = null;
    OhosDisplayService.instance.debugReset();
  });

  group('FlutifyPlatform on HarmonyOS', () {
    test('marks ohos as mobile and disables unsupported components', () {
      FlutifyPlatform.debugIsOhosOverride = true;
      expect(FlutifyPlatform.isOhos, isTrue);
      expect(FlutifyPlatform.isMobile, isTrue);
      expect(FlutifyPlatform.supportsInAppWebView, isTrue);
      // ArkWeb shows web pages, but has no DRM system Spotify accepts
      expect(FlutifyPlatform.supportsEmbeddedDrm, isFalse);
      expect(FlutifyPlatform.supportsMotionVideo, isTrue);
      expect(FlutifyPlatform.supportsNativeAppleMusicBackground, isFalse);
      expect(SpotifyLinkHandler.isSupported, isTrue);
    });
  });

  group('SpotifyAuthConstants for ohos', () {
    test('maps ohos consistently with mobile UA and desktop Connect OS', () {
      expect(
        SpotifyAuthConstants.webUserAgentForPlatform('ohos'),
        SpotifyAuthConstants.androidWebUserAgent,
      );
      expect(
        SpotifyAuthConstants.podcastUserAgentForPlatform('ohos'),
        contains('Android'),
      );
      expect(SpotifyAuthConstants.connectReceiverOsFor('ohos'), 'windows');
      expect(
        SpotifyAuthConstants.ohosWebViewUserAgent(
          'Mozilla/5.0 (Phone; OpenHarmony 6.0) AppleWebKit/537.36 (KHTML, '
          'like Gecko) Chrome/132.0.6834.88 Safari/537.36 '
          'ArkWeb/6.0.0.47 Mobile',
        ),
        'Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 (KHTML, '
        'like Gecko) Chrome/132.0.0.0 Mobile Safari/537.36',
      );
      expect(
        SpotifyAuthConstants.ohosWebViewUserAgent(null),
        SpotifyAuthConstants.androidWebUserAgent,
      );
      final sdk = SpotifyAuthConstants.jsSdkPlatformFor('ohos');
      expect(sdk.os, 'android');
      expect(sdk.deviceType, 'smartphone');
      expect(
        SpotifyAuthConstants.webPlatformIdentifierFor('ohos'),
        contains('mobile'),
      );
    });
  });

  group('UnsupportedDrmAudioEngine', () {
    test('reports isWidevineMissing error on playEme', () async {
      final engine = UnsupportedDrmAudioEngine();
      final errors = <EmePlaybackException>[];
      final sub = engine.emeErrors.listen(errors.add);
      addTearDown(() async {
        await sub.cancel();
        engine.dispose();
      });

      const content = EmeTrackContent(
        m4aPath: '/tmp/test.m4a',
        m3u8: '#EXTM3U',
        fileIdHex: 'deadbeef',
      );
      await expectLater(
        engine.playEme(content),
        throwsA(
          isA<EmePlaybackException>().having(
            (e) => e.isWidevineMissing,
            'isWidevineMissing',
            isTrue,
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(errors, hasLength(1));
      expect(errors.single.isWidevineMissing, isTrue);
    });
  });

  group('OhosMediaControls', () {
    const channel = MethodChannel('flutify/media_controls');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test(
      'forwards setTrack, setPlayback, and incoming button/seek events',
      () async {
        final calls = <MethodCall>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              calls.add(call);
              return null;
            });

        final controls = OhosMediaControls();
        final events = <MediaControlEvent>[];
        final sub = controls.events.listen(events.add);
        addTearDown(() async {
          await sub.cancel();
          controls.dispose();
        });

        await controls.setTrack(
          const MediaTrackInfo(
            id: 'track-1',
            title: 'Song',
            artist: 'Artist',
            album: 'Album',
            artUrl: 'https://example.com/cover.jpg',
            duration: Duration(seconds: 180),
          ),
        );
        await controls.setPlayback(
          const MediaPlaybackInfo(
            playing: true,
            buffering: false,
            position: Duration(seconds: 30),
            canNext: true,
            canPrevious: false,
          ),
        );

        expect(calls.map((c) => c.method), ['setTrack', 'setPlayback']);
        final trackArgs = calls[0].arguments as Map<Object?, Object?>;
        expect(trackArgs['id'], 'track-1');
        expect(trackArgs['durationMs'], 180000);
        final playbackArgs = calls[1].arguments as Map<Object?, Object?>;
        expect(playbackArgs['playing'], isTrue);
        expect(playbackArgs['positionMs'], 30000);

        // Simulate native -> Dart button and seek callbacks.
        const codec = StandardMethodCodec();
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              channel.name,
              codec.encodeMethodCall(const MethodCall('button', 'next')),
              (_) {},
            );
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              channel.name,
              codec.encodeMethodCall(const MethodCall('seek', 45000)),
              (_) {},
            );

        expect(events, hasLength(2));
        expect((events[0] as MediaButtonEvent).button, MediaButton.next);
        expect(
          (events[1] as MediaSeekEvent).position,
          const Duration(seconds: 45),
        );
      },
    );
  });

  group('HarmonyOS system channels', () {
    test('SystemProxyReader.fromOhos parses host, port, and exclusions', () {
      final settings = SystemProxyReader.fromOhos({
        'host': '127.0.0.1',
        'port': 7890,
        'exclusionList': ['localhost', '127.0.0.1', '*.local'],
      });
      expect(settings.http?.host, '127.0.0.1');
      expect(settings.http?.port, 7890);
      expect(settings.https?.host, '127.0.0.1');
      expect(settings.bypasses('localhost'), isTrue);
      expect(settings.bypasses('foo.local'), isTrue);
      expect(settings.bypasses('api.spotify.com'), isFalse);
    });

    test('localDeviceName queries flutify/device_info on ohos', () async {
      FlutifyPlatform.debugIsOhosOverride = true;
      const channel = MethodChannel('flutify/device_info');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'getDeviceName') return 'HUAWEI Mate 70 Pro';
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      expect(await localDeviceName(), 'HUAWEI Mate 70 Pro');
    });

    test('ScreenAwake invokes native channel on ohos', () async {
      FlutifyPlatform.debugIsOhosOverride = true;
      const channel = MethodChannel('flutify/screen_awake');
      final states = <bool>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'setKeepScreenOn') {
              states.add(call.arguments == true);
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final holder = Object();
      ScreenAwake.acquire(holder);
      ScreenAwake.release(holder);
      await Future<void>.delayed(Duration.zero);
      expect(states, [true, false]);
    });
  });

  group('HarmonyOS outer / cover screen adaptation', () {
    test('detects sub display mode and compact flip/pocket geometry', () {
      final sub = OhosDisplayState.fromMap({
        'isFoldable': true,
        'foldStatus': 'folded',
        'displayMode': 'sub',
        'width': 980,
        'height': 980,
        'densityPixels': 3.0,
      });
      expect(sub.isFoldable, isTrue);
      expect(sub.foldStatus, OhosFoldStatus.folded);
      expect(sub.displayMode, OhosFoldDisplayMode.sub);
      expect(sub.isOuterScreenForSize(const Size(340, 340)), isTrue);

      // Compact 1:1 cover screen (e.g. Pura X / Pocket 2) even without
      // explicit sub mode.
      expect(
        OhosDisplayState.initial.isOuterScreenForSize(const Size(340, 340)),
        isTrue,
      );

      // Standard unfolded phone or inner tablet display is NOT an outer screen.
      final expanded = OhosDisplayState.fromMap({
        'isFoldable': true,
        'foldStatus': 'expanded',
        'displayMode': 'full',
      });
      expect(expanded.isOuterScreenForSize(const Size(412, 915)), isFalse);
      expect(expanded.isOuterScreenForSize(const Size(840, 920)), isFalse);
    });

    test('OhosDisplayService updates on native displayStateChanged', () async {
      FlutifyPlatform.debugIsOhosOverride = true;
      const channel = MethodChannel('flutify/ohos_display');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'getDisplayState') {
              return <String, Object>{
                'isFoldable': true,
                'foldStatus': 'expanded',
                'displayMode': 'full',
              };
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      OhosDisplayService.instance.ensureStarted();
      await Future<void>.delayed(Duration.zero);
      expect(
        OhosDisplayService.instance.state.foldStatus,
        OhosFoldStatus.expanded,
      );

      const codec = StandardMethodCodec();
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            channel.name,
            codec.encodeMethodCall(
              const MethodCall('displayStateChanged', <String, Object>{
                'isFoldable': true,
                'foldStatus': 'folded',
                'displayMode': 'sub',
              }),
            ),
            (_) {},
          );
      expect(OhosDisplayService.instance.state.isSubDisplay, isTrue);
    });

    testWidgets('OhosCoverScreen renders cleanly on a 340x340 cover screen', (
      tester,
    ) async {
      var expanded = false;
      await tester.binding.setSurfaceSize(const Size(340, 340));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: OhosCoverScreen(onExpandFullUi: () => expanded = true),
        ),
      );
      await tester.pump();

      expect(find.text('Flutify'), findsOneWidget);
      expect(find.byIcon(Icons.open_in_full_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.open_in_full_rounded));
      expect(expanded, isTrue);
    });
  });
}
