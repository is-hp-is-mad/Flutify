import 'package:flutify_app/models/track_playback_exception.dart';
import 'package:flutify_app/services/audio_player_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const prefix = 'com.ryanheise.just_audio';

  late List<String> createdPlayers;
  late List<String> disposedPlayers;
  late List<String> eventsLog;
  late List<String> loads;
  late bool Function(String playerId, int loadCountForPlayer) shouldFailLoad;

  void mockPlayer(String id) {
    createdPlayers.add(id);
    eventsLog.add('init:$id');
    var loadCount = 0;
    MockStreamHandlerEventSink? events;

    void emit(int processingState) {
      events?.success({
        'processingState': processingState,
        'updateTime': DateTime.now().millisecondsSinceEpoch,
        'updatePosition': 0,
        'bufferedPosition': 0,
        'duration': 180000000,
        'currentIndex': 0,
      });
    }

    messenger.setMockStreamHandler(
      EventChannel('$prefix.events.$id'),
      MockStreamHandler.inline(onListen: (_, sink) => events = sink),
    );
    messenger.setMockStreamHandler(
      EventChannel('$prefix.data.$id'),
      MockStreamHandler.inline(onListen: (_, _) {}),
    );
    messenger.setMockMethodCallHandler(MethodChannel('$prefix.methods.$id'), (
      call,
    ) async {
      switch (call.method) {
        case 'load':
          loadCount++;
          loads.add('$id:${call.arguments}');
          eventsLog.add('load:$id');
          if (shouldFailLoad(id, loadCount)) {
            throw PlatformException(
              code: '1',
              message: 'MediaCodecRenderer error on reused player',
            );
          }
          emit(3);
          return {'duration': 180000000};
        case 'dispose':
          disposedPlayers.add(id);
          eventsLog.add('dispose:$id');
          return <Object?, Object?>{};
      }
      return <Object?, Object?>{};
    });
  }

  setUp(() {
    createdPlayers = [];
    disposedPlayers = [];
    eventsLog = [];
    loads = [];
    shouldFailLoad = (_, _) => false;
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.ryanheise.audio_session'),
      (_) async => null,
    );
    messenger.setMockMethodCallHandler(const MethodChannel('$prefix.methods'), (
      call,
    ) async {
      if (call.method == 'init') {
        mockPlayer((call.arguments as Map)['id'] as String);
      } else if (call.method == 'disposePlayer') {
        final id = (call.arguments as Map)['id'] as String;
        disposedPlayers.add(id);
        eventsLog.add('dispose:$id');
      }
      return <Object?, Object?>{};
    });
  });

  test(
    'older Android (API 23) disposes old player before loading next track',
    () async {
      final service = AudioPlayerService(null, true, () async => 23);
      addTearDown(service.dispose);

      await service.playFile('/track1.ogg');
      await pumpEventQueue();
      expect(createdPlayers, hasLength(1));
      expect(service.isPlaying, isTrue);

      await service.playFile('/track2.ogg');
      await pumpEventQueue();
      expect(createdPlayers, hasLength(2));
      expect(disposedPlayers, contains(createdPlayers.first));

      final disposeFirst = eventsLog.indexOf('dispose:${createdPlayers[0]}');
      final loadSecond = eventsLog.indexOf('load:${createdPlayers[1]}');
      expect(disposeFirst, greaterThan(-1));
      expect(loadSecond, greaterThan(disposeFirst));
      expect(service.isPlaying, isTrue);
    },
  );

  test('newer Android (API 34) reuses healthy player across tracks', () async {
    final service = AudioPlayerService(null, true, () async => 34);
    addTearDown(service.dispose);

    await service.playFile('/track1.ogg');
    await service.playFile('/track2.ogg');
    await pumpEventQueue();

    expect(createdPlayers, hasLength(1));
    expect(loads, hasLength(2));
    expect(service.isPlaying, isTrue);
  });

  test(
    'Android recovers by recreating player when reused player fails and remembers',
    () async {
      // Simulate a device where every player can only play its first track
      // and fails on the second load.
      shouldFailLoad = (_, loadCount) => loadCount >= 2;

      final service = AudioPlayerService(null, true, () async => 30);
      addTearDown(service.dispose);

      await service.playFile('/track1.ogg');
      await service.playFile('/track2.ogg');
      await pumpEventQueue();

      expect(createdPlayers, hasLength(2));
      expect(service.isPlaying, isTrue);

      // Track 3 should proactively recreate without failing on player #2 first.
      final loadsBeforeThird = loads.length;
      await service.playFile('/track3.ogg');
      await pumpEventQueue();

      expect(createdPlayers, hasLength(3));
      expect(loads.length - loadsBeforeThird, 1);
      expect(service.isPlaying, isTrue);
    },
  );

  test('truly broken track on Android still throws unavailable', () async {
    shouldFailLoad = (_, _) => true;

    final service = AudioPlayerService(null, true, () async => 23);
    addTearDown(service.dispose);

    await expectLater(
      service.playFile('/corrupt.ogg'),
      throwsA(
        isA<TrackPlaybackException>().having(
          (e) => e.kind,
          'kind',
          TrackPlaybackFailure.unavailable,
        ),
      ),
    );
  });
}
