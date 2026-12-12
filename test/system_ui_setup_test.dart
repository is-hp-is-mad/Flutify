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
        // 后台被媒体服务拉起：PlatformChannel 没有处理者，消息永远不回复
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
        // 第一次补设（1 秒后）仍然没界面
        async.elapse(const Duration(seconds: 4));
        expect(calls, 2);
        expect(setup.applied, isFalse);
        // Activity 接上了，第二次补设（2 秒后）成功，之后不再补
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
    // 切到后台再回来（缓存引擎换了新 Activity 时也是这样一路回到 resumed）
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
