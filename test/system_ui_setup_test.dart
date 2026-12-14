import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutify_app/core/utils/system_ui_setup.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('applies both settings when the platform replies', () async {
    var edgeToEdge = 0;
    var orientation = 0;
    final setup = SystemUiSetup(
      enableEdgeToEdge: () async => edgeToEdge++,
      applyOrientation: () async {
        orientation++;
        return true;
      },
      log: (_) {},
    );
    addTearDown(setup.dispose);
    expect(await setup.apply(), isTrue);
    expect(setup.applied, isTrue);
    expect((edgeToEdge, orientation), (1, 1));
  });

  test(
    'does not block startup when no activity answers, then retries with backoff',
    () {
      fakeAsync((async) {
        // Launched in the background by the media service: PlatformChannel has no
        // handler, so messages are never answered
        var answer = false;
        var calls = 0;
        final logs = <String>[];
        final setup = SystemUiSetup(
          enableEdgeToEdge: () {
            calls++;
            return answer ? Future.value() : Completer<void>().future;
          },
          applyOrientation: () async => answer,
          callTimeout: const Duration(seconds: 3),
          retryDelays: const [Duration(seconds: 1), Duration(seconds: 2)],
          log: logs.add,
        );
        bool? result;
        setup.apply().then((value) => result = value);
        async.elapse(const Duration(seconds: 3));
        expect(result, isFalse, reason: '最多等 3 秒就放行');
        expect(logs.single, contains('no reply'));
        // First retry (after 1 second) still has no UI
        async.elapse(const Duration(seconds: 4));
        expect(calls, 2);
        expect(setup.applied, isFalse);
        // The Activity is attached, the second retry (after 2 seconds) succeeds,
        // and no more retries follow
        answer = true;
        async.elapse(const Duration(seconds: 2));
        expect(calls, 3);
        expect(setup.applied, isTrue);
        async.elapse(const Duration(minutes: 1));
        expect(calls, 3);
        setup.dispose();
      });
    },
  );

  testWidgets('re-applies when the app comes back to the foreground', (
    tester,
  ) async {
    var calls = 0;
    final setup = SystemUiSetup(
      enableEdgeToEdge: () async => calls++,
      applyOrientation: () async => true,
      retryDelays: const [],
      log: (_) {},
    );
    addTearDown(setup.dispose);
    await setup.apply();
    expect(calls, 1);
    // Going to the background and back (a cached engine getting a new Activity
    // also goes all the way back to resumed like this)
    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    expect(calls, 2);
  });

  test('a failing call is reported and does not throw', () async {
    final logs = <String>[];
    final setup = SystemUiSetup(
      enableEdgeToEdge: () async =>
          throw PlatformException(code: 'unavailable'),
      applyOrientation: () async => true,
      retryDelays: const [],
      log: logs.add,
    );
    addTearDown(setup.dispose);
    expect(await setup.apply(), isFalse);
    expect(logs.first, contains('System UI call failed'));
  });
}
