import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 屏幕方向策略：手机锁定竖屏，平板与桌面不限制。
///
/// 以物理屏幕最短边（逻辑像素）< 600 判定为手机，与 Material 的紧凑窗口断点一致；
/// 平板可自由横竖屏，桌面端调用无效果。
class OrientationPolicy {
  OrientationPolicy._();

  static const double _phoneShortestSide = 600;

  /// 返回 `false` 表示现在还判断不了：后台启动时引擎还没有界面，尺寸是 0，
  /// 不能据此把平板当成手机锁竖屏，等界面出来再调一次（见 SystemUiSetup）。
  static Future<bool> apply() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return true;
    final views = PlatformDispatcher.instance.views;
    if (views.isEmpty) return false;
    final view = views.first;
    if (view.physicalSize.isEmpty || view.devicePixelRatio <= 0) return false;
    final logical = view.physicalSize / view.devicePixelRatio;
    if (logical.shortestSide >= _phoneShortestSide) return true;
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
    ]);
    return true;
  }
}
