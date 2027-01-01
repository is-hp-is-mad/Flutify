import 'dart:async';

import 'package:flutify_app/core/platform/flutify_platform.dart';
import 'package:flutify_app/models/track_playback_exception.dart';
import 'package:flutify_app/services/audio_player_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Plays through a stand-in for the HarmonyOS port of just_audio. Like the real
/// one it refuses a volume or speed before the player is prepared, reports that
/// a moment later and fails the load going on by then. It also refuses to pause
/// once the song is over.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const prefix = 'com.ryanheise.just_audio';

  late Completer<void> prepared;
  late Completer<void> loading;
  late List<double> volumes;
  late List<String> calls;
  late void Function(int processingState) emit;
  late void Function(String code) fail;

  /// What the next loads fail with, in order; loads after that succeed.
  late List<String> loadErrors;
  late List<String> loads;

  void mockPlayer(String id) {
    MockStreamHandlerEventSink? events;
    Completer<Object?>? load;
    var state = 0;
    emit = (processingState) {
      state = processingState;
      events?.success({
        'processingState': processingState,
        'updateTime': DateTime.now().millisecondsSinceEpoch,
        'updatePosition': processingState == 4 ? 180000000 : 0,
        'bufferedPosition': 0,
        'duration': 180000000,
        'currentIndex': 0,
      });
    };
    fail = (code) => events?.error(code: code);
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
    ) {
      calls.add(call.method);
      switch (call.method) {
        case 'pause' when state == 4:
          return Future.error(PlatformException(code: '5400102'));
        case 'load':
          final pending = load = Completer<Object?>();
          if (!loading.isCompleted) loading.complete();
          loads.add('${call.arguments}');
          if (loadErrors.isNotEmpty) {
            final code = loadErrors.removeAt(0);
            Timer(
              const Duration(milliseconds: 5),
              () => pending.completeError(PlatformException(code: code)),
            );
            return pending.future;
          }
          unawaited(
            prepared.future.then((_) {
              if (pending.isCompleted) return;
              emit(3);
              pending.complete({'duration': 180000000});
            }),
          );
          return pending.future;
        case 'setVolume' || 'setSpeed':
          if (call.method == 'setVolume') {
            volumes.add((call.arguments as Map)['volume'] as double);
          }
          if (state == 0) {
            Timer(const Duration(milliseconds: 5), () {
              if (load case final pending? when !pending.isCompleted) {
                pending.completeError(PlatformException(code: '5400102'));
              }
            });
          }
      }
      return Future.value(<Object?, Object?>{});
    });
  }

  setUp(() {
    FlutifyPlatform.debugIsOhosOverride = true;
    prepared = Completer();
    loading = Completer();
    volumes = [];
    calls = [];
    loadErrors = [];
    loads = [];
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.ryanheise.audio_session'),
      (_) async => null,
    );
    messenger.setMockMethodCallHandler(const MethodChannel('$prefix.methods'), (
      call,
    ) async {
      if (call.method == 'init') {
        mockPlayer((call.arguments as Map)['id'] as String);
      }
      return <Object?, Object?>{};
    });
  });

  tearDown(() => FlutifyPlatform.debugIsOhosOverride = null);

  test('the volume does not fail the song that is loading', () async {
    final service = AudioPlayerService();
    addTearDown(service.dispose);

    // Restored at startup, before anything plays
    await service.setVolume(0.6);
    final playing = service.playFile('/song.ogg', autoplay: false);
    await loading.future;
    unawaited(service.setVolume(0.4));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(volumes, isEmpty);
    prepared.complete();
    await playing;
    await pumpEventQueue();

    expect(volumes.last, 0.4);
    expect(calls.indexOf('setSpeed'), greaterThan(calls.indexOf('load')));
  });

  test('pausing after the end of a song reaches the player', () async {
    final service = AudioPlayerService();
    addTearDown(service.dispose);
    prepared.complete();
    await service.playFile('/song.ogg');
    await pumpEventQueue();
    expect(service.isPlaying, isTrue);

    emit(4);
    await pumpEventQueue();
    await service.pause();

    // Otherwise the next seek starts the song again
    expect(calls, contains('pause'));
    expect(service.isPlaying, isFalse);
  });

  /// What picking the song once more used to fix.
  for (final code in ['5400102', '5400103', '5400106', '5411007']) {
    test('a song that fails to load once ($code) still plays', () async {
      final service = AudioPlayerService();
      addTearDown(service.dispose);
      prepared.complete();
      await service.playFile('/a.ogg');

      loadErrors = [code];
      await service.playFile('/b.ogg');
      await pumpEventQueue();

      expect(loads, hasLength(3));
      expect(loads.last, contains('b.ogg'));
      expect(service.isPlaying, isTrue);
    });
  }

  Matcher failsWith(TrackPlaybackFailure kind) => throwsA(
    isA<TrackPlaybackException>().having((e) => e.kind, 'kind', kind),
  );

  test('a song that can never be played is reported as such', () async {
    final service = AudioPlayerService();
    addTearDown(service.dispose);
    prepared.complete();
    loadErrors = List.filled(10, '5400106', growable: true);

    await expectLater(
      service.playFile('/broken.ogg'),
      failsWith(TrackPlaybackFailure.unavailable),
    );
    expect(loads, hasLength(3));

    // And the next one starts as usual
    loadErrors = [];
    await service.playFile('/next.ogg');
    await pumpEventQueue();
    expect(service.isPlaying, isTrue);
  });

  test('a player that keeps refusing is not blamed on the song', () async {
    final service = AudioPlayerService();
    addTearDown(service.dispose);
    loadErrors = List.filled(10, '5400105', growable: true);

    await expectLater(
      service.playFile('/song.ogg'),
      failsWith(TrackPlaybackFailure.network),
    );
  });

  test('a song picked between two attempts wins', () async {
    final service = AudioPlayerService();
    addTearDown(service.dispose);
    prepared.complete();
    loadErrors = ['5400103'];

    final first = service.playFile('/a.ogg');
    await loading.future;
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await service.playFile('/b.ogg');
    await first;
    await Future<void>.delayed(const Duration(milliseconds: 300));

    expect(loads, hasLength(2));
    expect(loads.last, contains('b.ogg'));
    expect(service.isPlaying, isTrue);
  });

  test('stopping ends the attempts', () async {
    final service = AudioPlayerService();
    addTearDown(service.dispose);
    prepared.complete();
    loadErrors = ['5400103'];

    final playing = service.playFile('/a.ogg');
    await loading.future;
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await service.stop();
    await playing;

    expect(loads, hasLength(1));
    expect(service.isPlaying, isFalse);
  });

  test('an error of the song before does not reach the new one', () async {
    final service = AudioPlayerService();
    addTearDown(service.dispose);
    await service
        .playFile('/a.ogg', autoplay: false)
        .timeout(const Duration(milliseconds: 50), onTimeout: () {});
    final failOld = fail;
    final emitOld = emit;

    // Still loading when the next one is picked
    final playing = service.playFile('/b.ogg');
    failOld('5400103');
    emitOld(0);
    prepared.complete();
    await playing;
    await pumpEventQueue();

    expect(loads, hasLength(2));
    expect(service.isPlaying, isTrue);
  });
}
