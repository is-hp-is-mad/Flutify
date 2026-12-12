import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'orientation_policy.dart';

/// 启动时的系统界面设置：内容铺满（edge-to-edge）与手机竖屏锁定。
///
/// 安卓上这两条消息由 Activity 上的 PlatformPlugin 处理。audio_service 让 Activity 和后台媒体服务
/// 共用一个引擎：系统（HyperOS 控制中心、蓝牙 / 车机、桌面小组件等）绑定媒体服务时，会先在后台
/// 把 Dart `main` 跑起来，这时还没有 Activity，Flutter 的 PlatformChannel 收到消息直接丢掉、不回复，
/// `await` 永远等不到结果，启动就停在「Preparing runtime」。之后再点开应用，Activity 接上的是同一个
/// 缓存引擎，main 不会重跑，只能等看门狗报超时。
///
/// 所以这里每次调用都限时，等不到就不再挡住启动；界面真正回到前台（resumed）时再设一次，
/// 后台也按退避间隔补几次。之后每次回到前台都重设：缓存引擎换了新 Activity 时这两项会被重置。
class SystemUiSetup {
  SystemUiSetup({
    Future<void> Function()? enableEdgeToEdge,
    Future<bool> Function()? applyOrientation,
    this.callTimeout = const Duration(seconds: 3),
    this.retryDelays = const [
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
    ],
    void Function(String message)? log,
  }) : _enableEdgeToEdge =
           enableEdgeToEdge ??
           (() => SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge)),
       _applyOrientation = applyOrientation ?? OrientationPolicy.apply,
       _log = log ?? debugPrint;

  /// 应用里用的那一份。
  static final SystemUiSetup instance = SystemUiSetup();

  final Future<void> Function() _enableEdgeToEdge;
  final Future<bool> Function() _applyOrientation;
  final void Function(String message) _log;

  /// 单条平台消息最多等多久。正常有 Activity 时几毫秒就回来了。
  final Duration callTimeout;

  /// 第一次没设上时，后台补设的间隔（依次等待，全部用完就只靠回到前台时再设）。
  final List<Duration> retryDelays;

  bool _applied = false;
  int _attempt = 0;
  Future<bool>? _running;
  Timer? _retryTimer;
  int _retryIndex = 0;
  AppLifecycleListener? _lifecycle;

  /// 两项都已确认设上。
  bool get applied => _applied;

  /// 启动时调用：最多等 [callTimeout]，返回是否已经设上。没设上也不抛错，交给后台补设和回到前台时重设。
  Future<bool> apply() async {
    _listenForResume();
    final ok = await _attemptOnce('startup');
    if (!ok) _scheduleRetry();
    return ok;
  }

  Future<bool> _attemptOnce(String reason) {
    final running = _running;
    if (running != null) return running;
    final future = _run(reason).whenComplete(() => _running = null);
    _running = future;
    return future;
  }

  Future<bool> _run(String reason) async {
    final attempt = ++_attempt;
    final watch = Stopwatch()..start();
    final results = await Future.wait([
      _timed(_enableEdgeToEdge().then((_) => true)),
      _timed(_applyOrientation()),
    ]);
    final edgeToEdge = results[0];
    final orientation = results[1];
    final ok = edgeToEdge != false && orientation != false;
    _log(
      '[Startup] System UI attempt $attempt ($reason): '
      'edge-to-edge ${_describe(edgeToEdge)}, '
      'orientation ${_describe(orientation)}, '
      '${watch.elapsedMilliseconds}ms',
    );
    if (ok) {
      _applied = true;
      _retryTimer?.cancel();
      _retryTimer = null;
    }
    return ok;
  }

  /// `true` 成功，`false` 失败或暂时做不了（例如还没有界面尺寸），`null` 超时没回复。
  Future<bool?> _timed(Future<bool> call) => call
      .then<bool?>((value) => value)
      .timeout(callTimeout, onTimeout: () => null)
      .catchError((Object error) {
        _log('[Startup] System UI call failed: $error');
        return false;
      });

  static String _describe(bool? result) => switch (result) {
    true => 'ok',
    false => 'skipped',
    null => 'no reply',
  };

  void _scheduleRetry() {
    if (_applied || _retryTimer != null) return;
    if (_retryIndex >= retryDelays.length) return;
    final delay = retryDelays[_retryIndex++];
    _retryTimer = Timer(delay, () async {
      _retryTimer = null;
      final ok = await _attemptOnce('retry');
      if (!ok) _scheduleRetry();
    });
  }

  void _listenForResume() {
    if (_lifecycle != null) return;
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(_attemptOnce('resume')),
    );
  }

  @visibleForTesting
  void dispose() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _lifecycle?.dispose();
    _lifecycle = null;
  }
}
