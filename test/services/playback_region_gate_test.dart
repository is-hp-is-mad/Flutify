import 'dart:async';

import 'package:flutify_app/services/auth/login_region_check.dart';
import 'package:flutify_app/services/playback/playback_region_gate.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(LoginRegionCheck.resetForTest);
  tearDown(LoginRegionCheck.resetForTest);

  test('出口在中国大陆时拦下，其他地区放行', () async {
    var probeCalls = 0;
    String code = 'CN';
    final gate = PlaybackRegionGate(
      probe: () async {
        probeCalls++;
        return LoginRegion(code);
      },
    );

    final blocked = await gate.ensureAllowed();
    expect(blocked?.code, 'CN');
    expect(gate.isBlocked, isTrue);

    // Later playback starts in the same run use the cache directly, without
    // opening another headless WebView
    expect(await gate.ensureAllowed(), isNotNull);
    expect(probeCalls, 1);

    code = 'JP';
    gate.markNetworkChanged();
    expect(await gate.ensureAllowed(), isNull);
    expect(gate.isBlocked, isFalse);
    expect(probeCalls, 2);
  });

  test('检测不到出口（网络不通 / 测试环境）不拦播放', () async {
    final gate = PlaybackRegionGate(
      probe: () async => const LoginRegion.unknown(),
    );
    expect(await gate.ensureAllowed(), isNull);
    expect(gate.isBlocked, isFalse);
  });

  test('并发起播只跑一次检测', () async {
    var probeCalls = 0;
    final gate = PlaybackRegionGate(
      probe: () async {
        probeCalls++;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        return const LoginRegion('CN');
      },
    );

    final results = await Future.wait([
      gate.ensureAllowed(),
      gate.ensureAllowed(),
    ]);
    expect(probeCalls, 1);
    expect(results.every((r) => r?.code == 'CN'), isTrue);
  });

  test('设置里关掉检测：连探针都不调用', () async {
    var probeCalls = 0;
    final gate = PlaybackRegionGate(
      enabled: () => false,
      probe: () async {
        probeCalls++;
        return const LoginRegion('CN');
      },
    );

    expect(await gate.ensureAllowed(), isNull);
    expect(probeCalls, 0);
  });

  test('本次打开跳过：登录页和播放侧共用同一个标记', () async {
    var probeCalls = 0;
    final gate = PlaybackRegionGate(
      probe: () async {
        probeCalls++;
        return const LoginRegion('CN');
      },
    );

    expect(LoginRegionCheck.skippedThisRun, isFalse);
    expect(await gate.ensureAllowed(), isNotNull, reason: '没跳过时照常检测');

    expect(LoginRegionCheck.skipForThisRun(), isTrue);
    expect(LoginRegionCheck.skipForThisRun(), isFalse, reason: '只记第一次');

    // No checks while skipped: the probe does not run even once more
    expect(await gate.ensureAllowed(), isNull);
    expect(probeCalls, 1);

    // Checks resume after a restart (the in-memory flag resets): the next
    // playback start probes again
    LoginRegionCheck.resetForTest();
    gate.markNetworkChanged();
    expect(await gate.ensureAllowed(), isNotNull);
    expect(probeCalls, 2);
  });

  test('检测抛异常按未知处理，不影响播放', () async {
    final gate = PlaybackRegionGate(
      probe: () async => throw StateError('probe broke'),
    );
    // Exceptions go to the caller (PlaybackProvider's try/catch), which files
    // them as "unknown"
    await expectLater(gate.ensureAllowed(), throwsStateError);
  });

  test('播放中反复复查时，新歌起播沿用上次结果，不再等检测', () async {
    var probeCalls = 0;
    var code = 'JP';
    final gate = PlaybackRegionGate(
      probe: () async {
        probeCalls++;
        return LoginRegion(code);
      },
    );
    expect(await gate.ensureAllowed(), isNull);
    gate.recheckLive();
    expect(await gate.ensureAllowed(), isNull);
    expect(probeCalls, 1);

    // The live check itself does look again, and its verdict counts
    code = 'CN';
    expect((await gate.recheck())?.code, 'CN');
    expect((await gate.ensureAllowed())?.code, 'CN');
    expect(probeCalls, 2);

    // Blocked, then fixed without a network change event: not held against
    // the next start
    code = 'JP';
    gate.recheckLive();
    expect(await gate.ensureAllowed(), isNull);
    expect(probeCalls, 3);
  });

  test('网络变动前发出的检测，结果不算数', () async {
    final first = Completer<LoginRegion>();
    var probeCalls = 0;
    final gate = PlaybackRegionGate(
      probe: () => ++probeCalls == 1
          ? first.future
          : Future.value(const LoginRegion('CN')),
    );
    final before = gate.ensureAllowed();
    gate.markNetworkChanged();
    first.complete(const LoginRegion('JP'));
    expect(await before, isNull);
    expect((await gate.ensureAllowed())?.code, 'CN');
  });

  test('预先检测：第一首不用等；关掉检测时不发请求', () async {
    var quick = 0;
    var probes = 0;
    var enabled = false;
    final gate = PlaybackRegionGate(
      enabled: () => enabled,
      probe: () async {
        probes++;
        return const LoginRegion('JP');
      },
      quickProbe: () async {
        quick++;
        return 'JP';
      },
    );
    await gate.warmUp();
    expect(quick, 0);
    enabled = true;
    await gate.warmUp();
    expect(await gate.ensureAllowed(), isNull);
    expect((quick, probes), (1, 0));
  });

  test('关闭网络变动自动复查时，markNetworkChanged 保留上次检测结果', () async {
    var probeCalls = 0;
    var recheck = false;
    var code = 'SG';
    final gate = PlaybackRegionGate(
      recheckOnNetworkChange: () => recheck,
      probe: () async {
        probeCalls++;
        return LoginRegion(code);
      },
    );

    expect(await gate.ensureAllowed(), isNull);
    expect(probeCalls, 1);

    code = 'CN';
    gate.markNetworkChanged();
    expect(await gate.ensureAllowed(), isNull, reason: '未开启网络变动复查，沿用上次结果');
    expect(probeCalls, 1);

    recheck = true;
    gate.markNetworkChanged();
    expect((await gate.ensureAllowed())?.code, 'CN');
    expect(probeCalls, 2);
  });
}
