import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hyper_glass/hyper_glass.dart';
import 'package:provider/provider.dart';

import '../core/theme/accent_colors.dart';
import '../core/theme/md3e_theme.dart';
import '../models/appearance.dart';
import '../services/storage/preferences_store.dart';

/// 外观设置：主题模式、强调色、动态取色、液态玻璃、纯黑、字号、圆角、减弱动效、增加对比度。
///
/// - 修改立即通知（界面实时预览），写入存储做 300ms 防抖（拖动滑杆时不会每帧写盘）；
/// - 动态取色的封面色由 `DynamicAccentSync` 写入 [setArtworkColor]，关闭动态取色时忽略。
class AppearanceProvider extends ChangeNotifier {
  final PreferencesStore _prefs;

  AppearanceSettings _settings = AppearanceSettings.defaults;
  Color? _artworkAccent;
  Timer? _saveTimer;

  AppearanceProvider(this._prefs) {
    final raw = _prefs.appearanceJson;
    if (raw.isNotEmpty) {
      try {
        final json = jsonDecode(raw);
        if (json is Map<String, dynamic>) {
          _settings = AppearanceSettings.fromJson(json);
        }
      } catch (_) {
        // 存储内容损坏：沿用默认外观
      }
    }
    _syncHyperRender();
  }

  AppearanceSettings get settings => _settings;

  /// 本次实际使用的强调色：动态取色且已有封面色时用封面色，否则用用户所选。
  Color get accent => _settings.dynamicAccent && _artworkAccent != null ? _artworkAccent! : _settings.accent;

  ThemeData theme(Brightness brightness) => MD3ETheme.build(brightness, _settings, accent);

  /// 应用实际的明暗（「跟随系统」时取系统明暗），不受页面局部 [Theme] 覆盖影响。
  ///
  /// 播放页整页按深色主题绘制（前景固定白色），但流动背景的压暗层跟应用明暗走，
  /// 与 Apple Music 7.0 的 `lyrics_bg_layer_*_scrim`（values / values-night）一致。
  /// 没有 [AppearanceProvider]（测试、自检）时退回当前 [Theme]。
  static Brightness brightnessOf(BuildContext context) {
    final mode = context.select<AppearanceProvider?, ThemeMode?>((a) => a?.settings.themeMode);
    return switch (mode) {
      ThemeMode.light => Brightness.light,
      ThemeMode.dark => Brightness.dark,
      ThemeMode.system => MediaQuery.platformBrightnessOf(context),
      null => Theme.of(context).brightness,
    };
  }

  void update(AppearanceSettings settings) {
    if (settings == _settings) return;
    _settings = settings;
    _syncHyperRender();
    notifyListeners();
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 300), _save);
  }

  void _syncHyperRender() {
    hyperRenderController.setMode(_settings.effectiveHyperRenderMode);
    if (defaultTargetPlatform == TargetPlatform.android &&
        _settings.glassMaterial == GlassMaterial.hyper) {
      unawaited(hyperRenderController.ensureCapabilitiesLoaded());
    }
  }

  void reset() => update(AppearanceSettings.defaults);

  /// 当前播放曲目的封面主色（null 表示无播放 / 取色失败）。
  void setArtworkColor(Color? artwork) {
    final vivid = artwork == null ? null : AccentColors.vivid(artwork);
    if (vivid == _artworkAccent) return;
    _artworkAccent = vivid;
    if (_settings.dynamicAccent) notifyListeners();
  }

  void _save() => _prefs.setAppearanceJson(jsonEncode(_settings.toJson()));

  @override
  void dispose() {
    // 退出前把尚未写盘的修改落盘
    if (_saveTimer?.isActive ?? false) _save();
    _saveTimer?.cancel();
    super.dispose();
  }
}
