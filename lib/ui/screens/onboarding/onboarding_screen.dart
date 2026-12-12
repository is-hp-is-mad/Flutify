import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../models/app_preferences.dart';
import '../../../models/appearance.dart';
import '../../../providers/appearance_provider.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/connect_provider.dart';
import '../../../providers/playback_provider.dart';
import '../../../providers/preferences_provider.dart';
import '../../../services/connect/connect_service.dart';
import '../../../services/lyric_bridge/lyric_metadata_controls.dart';
import '../../../services/taskbar_lyrics/taskbar_lyrics_controls.dart';
import '../../shell/desktop/desktop_integration.dart';
import '../../shell/desktop/desktop_window.dart';
import '../../shell/desktop/window_frame.dart';
import '../../shell/shell_breakpoints.dart';
import '../../widgets/ambient_glow.dart';
import '../../widgets/app_button.dart';
import '../settings/sections/connect_section.dart';
import '../settings/sections/playback_section.dart';
import '../settings/widgets/accent_picker.dart';
import '../settings/widgets/lyrics_source_order_tile.dart';
import '../settings/widgets/settings_menu_field.dart';
import '../settings/widgets/settings_section.dart';
import '../settings/widgets/settings_segmented.dart';
import '../settings/widgets/settings_slider_tile.dart';

/// 入门引导：登录后第一次自动弹出（见 `OnboardingPromptBinding`），设置页「启动 › 入门引导」可重新打开。
///
/// 每页一组常用开关，改动即时生效、和设置页写同一份偏好；页面顺序：
/// 外观 → Spotify 畅联 → 播放 → 歌词 →（有平台专属功能时）这台设备 → 完成。
/// 任何方式离开（跳过、走完、返回键）都记为已走过，之后登录不再自动弹出。
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  static const String routeName = '/onboarding';

  /// 以全屏对话框形式打开（根导航，盖住整个主框架）。
  static Future<void> open(BuildContext context) {
    return Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        settings: const RouteSettings(name: routeName),
        builder: (_) => const OnboardingScreen(),
      ),
    );
  }

  /// 测试用：覆盖平台判断（默认取 [defaultTargetPlatform]）。
  @visibleForTesting
  static TargetPlatform? debugPlatform;

  static TargetPlatform get _platform => debugPlatform ?? defaultTargetPlatform;

  static bool get _isAndroid => !kIsWeb && _platform == TargetPlatform.android;

  static bool get _isDesktop =>
      !kIsWeb &&
      (_platform == TargetPlatform.windows || _platform == TargetPlatform.macOS || _platform == TargetPlatform.linux);

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pages = PageController();
  int _index = 0;
  late final PreferencesProvider _preferences;

  @override
  void initState() {
    super.initState();
    _preferences = context.read<PreferencesProvider>();
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Duration get _pageDuration =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 320);

  void _go(int index, int count) {
    final target = index.clamp(0, count - 1);
    if (_pageDuration == Duration.zero) {
      _pages.jumpToPage(target);
    } else {
      unawaited(_pages.animateToPage(target, duration: _pageDuration, curve: Curves.easeOutCubic));
    }
  }

  /// 跳过、走完、返回键都算走过：之后登录不再自动弹出。
  void _markDone() => _preferences.setOnboardingDone(true);

  void _close() {
    _markDone();
    Navigator.of(context).maybePop();
  }

  List<_OnboardingStep> _steps(BuildContext context) {
    final l10n = context.l10n;
    final device = _deviceTiles(context);
    return [
      _OnboardingStep(
        key: 'appearance',
        icon: Icons.palette_rounded,
        title: l10n.onboardingAppearanceTitle,
        body: l10n.onboardingAppearanceBody,
        tiles: const [_ThemeTile(), _MaterialTile(), _AccentTile(), _DynamicAccentTile()],
      ),
      _OnboardingStep(
        key: 'connect',
        icon: Icons.devices_rounded,
        title: l10n.onboardingConnectTitle,
        body: l10n.onboardingConnectBody,
        tiles: const [ConnectEnabledTile(), _ConnectStatusTile(), _ConnectNameTile()],
      ),
      _OnboardingStep(
        key: 'playback',
        icon: Icons.play_circle_rounded,
        title: l10n.onboardingPlaybackTitle,
        body: l10n.onboardingPlaybackBody,
        tiles: [
          const DefaultRepeatTile(),
          const _AutoplayTile(),
          const _NormalizeTile(),
          const _CanvasTile(),
          if (OnboardingScreen._isAndroid) ...const [_SwipePlayNextTile(), _SwipeLibraryTile()],
        ],
      ),
      _OnboardingStep(
        key: 'lyrics',
        icon: Icons.lyrics_rounded,
        title: l10n.onboardingLyricsTitle,
        body: l10n.onboardingLyricsBody,
        tiles: const [
          _RichLyricsTile(),
          _KaraokeTile(),
          _BilingualTile(),
          _AutoTranslateTile(),
          _LyricsAlignTile(),
          _LyricsSizeTile(),
          _LyricsSourceOrderTile(),
        ],
      ),
      if (device.isNotEmpty)
        _OnboardingStep(
          key: 'device',
          icon: Icons.devices_other_rounded,
          title: l10n.onboardingDeviceTitle,
          body: l10n.onboardingDeviceBody,
          tiles: device,
        ),
      _OnboardingStep(
        key: 'done',
        icon: Icons.check_circle_rounded,
        title: l10n.onboardingDoneTitle,
        body: l10n.onboardingDoneBody,
        tiles: const [],
      ),
    ];
  }

  /// 只在这台设备上有的功能：Windows 任务栏歌词 / 托盘，桌面记住窗口，Android 蓝牙（车机）歌词。
  static List<Widget> _deviceTiles(BuildContext context) {
    TaskbarLyricsControls? taskbar;
    LyricMetadataControls? bluetooth;
    try {
      taskbar = context.read<TaskbarLyricsControls?>();
    } on ProviderNotFoundException {
      taskbar = null;
    }
    try {
      bluetooth = context.read<LyricMetadataControls?>();
    } on ProviderNotFoundException {
      bluetooth = null;
    }
    return [
      if (taskbar != null) const _TaskbarLyricsTile(),
      if (DesktopTray.supported) const _CloseToTrayTile(),
      if (OnboardingScreen._isDesktop) const _RememberWindowTile(),
      if (bluetooth != null) _BluetoothLyricsTile(controls: bluetooth),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final steps = _steps(context);
    final count = steps.length;
    final index = _index.clamp(0, count - 1);
    final last = index == count - 1;
    final wideWindow = DesktopWindow.enabled && ShellBreakpoints.isDesktop(MediaQuery.sizeOf(context).width);
    // macOS：左上角原生交通灯，步骤点让开它；Windows / Linux 宽窗口右上角浮着自绘的窗口按钮（见 WindowFrame），
    // 所以顶栏右侧不放任何按钮，「跳过」放在左下角
    final macTitlebar = wideWindow && DesktopWindow.macNativeWindow;

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _markDone();
      },
      child: Scaffold(
        body: Stack(
          children: [
            const AmbientGlow(),
            if (wideWindow)
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: WindowFrame.captionHeightMac,
                child: WindowDragArea(child: SizedBox.expand()),
              ),
            SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(macTitlebar ? DesktopWindow.macTrafficLightsInset : 20, 8, 20, 0),
                    child: SizedBox(
                      height: 48,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Semantics(
                          label: l10n.onboardingStepLabel(index + 1, count),
                          child: ExcludeSemantics(
                            child: _StepDots(count: count, index: index),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: PageView.builder(
                      controller: _pages,
                      itemCount: count,
                      onPageChanged: (i) => setState(() => _index = i),
                      itemBuilder: (context, i) => _StepPage(step: steps[i]),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: _StepPage.maxWidth),
                        child: Row(
                          children: [
                            // 左下角「跳过」，右下角「上一步 / 下一步」；最后一页不再显示跳过
                            if (!last)
                              AppButton.text(
                                key: const ValueKey('onboarding-skip'),
                                onPressed: _close,
                                child: Text(l10n.onboardingSkip),
                              ),
                            const Spacer(),
                            if (index > 0) ...[
                              AppButton.text(
                                key: const ValueKey('onboarding-back'),
                                onPressed: () => _go(index - 1, count),
                                child: Text(l10n.onboardingBack),
                              ),
                              const SizedBox(width: 8),
                            ],
                            AppButton.filled(
                              key: const ValueKey('onboarding-next'),
                              onPressed: last ? _close : () => _go(index + 1, count),
                              child: Text(last ? l10n.onboardingStart : l10n.onboardingNext),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OnboardingStep {
  final String key;
  final IconData icon;
  final String title;
  final String body;
  final List<Widget> tiles;

  const _OnboardingStep({
    required this.key,
    required this.icon,
    required this.title,
    required this.body,
    required this.tiles,
  });
}

/// 一页：图标 + 大标题 + 说明 + 一组设置行（与设置页同一套行组件，两种材质下观感一致）。
class _StepPage extends StatelessWidget {
  final _OnboardingStep step;

  const _StepPage({required this.step});

  static const double maxWidth = 520;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return SingleChildScrollView(
      key: PageStorageKey('onboarding-${step.key}'),
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: maxWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(color: colorScheme.primaryContainer, shape: BoxShape.circle),
                  child: Icon(step.icon, size: 28, color: colorScheme.onPrimaryContainer),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                step.title,
                style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3),
              ),
              const SizedBox(height: 8),
              Text(step.body, style: theme.textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant)),
              const SizedBox(height: 24),
              if (step.tiles.isNotEmpty) SettingsSection(title: '', children: step.tiles),
            ],
          ),
        ),
      ),
    );
  }
}

/// 顶部进度点：当前页拉长成胶囊。
class _StepDots extends StatelessWidget {
  final int count;
  final int index;

  const _StepDots({required this.count, required this.index});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final duration = MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 220);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: duration,
            curve: Curves.easeOutCubic,
            margin: const EdgeInsets.only(right: 6),
            width: i == index ? 20 : 6,
            height: 6,
            decoration: BoxDecoration(
              color: i == index ? colorScheme.primary : colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
      ],
    );
  }
}

// ── 外观 ────────────────────────────────────────────────────────────────

class _ThemeTile extends StatelessWidget {
  const _ThemeTile();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final provider = context.read<AppearanceProvider>();
    final mode = context.select<AppearanceProvider, ThemeMode>((p) => p.settings.themeMode);
    return SettingsTile(
      title: l10n.settingsThemeMode,
      below: SettingsSegmented<ThemeMode>(
        values: const [ThemeMode.system, ThemeMode.light, ThemeMode.dark],
        selected: mode,
        labelOf: (m) => switch (m) {
          ThemeMode.system => l10n.settingsThemeSystem,
          ThemeMode.light => l10n.settingsThemeLight,
          ThemeMode.dark => l10n.settingsThemeDark,
        },
        onChanged: (m) => provider.update(provider.settings.copyWith(themeMode: m)),
      ),
    );
  }
}

class _MaterialTile extends StatelessWidget {
  const _MaterialTile();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final provider = context.read<AppearanceProvider>();
    final material = context.select<AppearanceProvider, GlassMaterial>((p) => p.settings.glassMaterial);
    return SettingsTile(
      title: l10n.settingsGlassMaterial,
      below: SettingsSegmented<GlassMaterial>(
        values: GlassMaterial.values,
        selected: material,
        labelOf: (m) => switch (m) {
          GlassMaterial.liquid => l10n.settingsGlassMaterialLiquid,
          GlassMaterial.hyper => l10n.settingsGlassMaterialHyper,
        },
        onChanged: (m) => provider.update(provider.settings.copyWith(glassMaterial: m)),
      ),
    );
  }
}

/// 强调色：和设置「强调色」同一个色板；跟随封面取色打开时色板变淡。
class _AccentTile extends StatelessWidget {
  const _AccentTile();

  @override
  Widget build(BuildContext context) {
    final provider = context.read<AppearanceProvider>();
    final settings = context.select<AppearanceProvider, AppearanceSettings>((p) => p.settings);
    return SettingsTile(
      key: const ValueKey('onboarding-accent'),
      title: context.l10n.settingsAccentSection,
      below: AccentPicker(
        selected: settings.accent,
        dimmed: settings.dynamicAccent,
        onChanged: (color) => provider.update(provider.settings.copyWith(accent: color)),
      ),
    );
  }
}

class _DynamicAccentTile extends StatelessWidget {
  const _DynamicAccentTile();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final provider = context.read<AppearanceProvider>();
    final value = context.select<AppearanceProvider, bool>((p) => p.settings.dynamicAccent);
    return SettingsSwitchTile(
      title: l10n.settingsDynamicAccent,
      subtitle: l10n.settingsDynamicAccentSubtitle,
      value: value,
      onChanged: (v) => provider.update(provider.settings.copyWith(dynamicAccent: v)),
    );
  }
}

// ── Spotify 畅联 ─────────────────────────────────────────────────────────

/// 本机播放端此刻是否已出现在账号的设备列表里，开关打开后就能看到它变化。
class _ConnectStatusTile extends StatelessWidget {
  const _ConnectStatusTile();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final enabled = context.select<PreferencesProvider, bool>((p) => p.prefs.connectEnabled);
    final signedIn = _select<AuthProvider, bool>(context, (a) => a.isSignedIn) ?? false;
    final state = _select<ConnectProvider, (ConnectStatus, bool)>(context, (c) => (c.status, c.receiverOnline));
    final (String text, IconData icon, Color color) = switch ((enabled, signedIn, state)) {
      (false, _, _) => (l10n.onboardingConnectOff, Icons.portable_wifi_off_rounded, colorScheme.onSurfaceVariant),
      (true, false, _) ||
      (true, true, null) => (l10n.onboardingConnectSignedOut, Icons.login_rounded, colorScheme.onSurfaceVariant),
      (true, true, (_, true)) => (l10n.onboardingConnectOnline, Icons.check_circle_rounded, colorScheme.primary),
      (true, true, (ConnectStatus.offline, false)) => (
        l10n.onboardingConnectOffline,
        Icons.cloud_off_rounded,
        colorScheme.error,
      ),
      (true, true, (_, false)) => (l10n.onboardingConnectPending, Icons.sync_rounded, colorScheme.onSurfaceVariant),
    };
    return SettingsTile(
      key: const ValueKey('onboarding-connect-status'),
      title: l10n.onboardingConnectStatus,
      subtitle: text,
      trailing: Icon(icon, color: color, size: 22),
    );
  }

  /// 测试或精简装配里可能没有对应 Provider：取不到就当作未知。
  static R? _select<T, R>(BuildContext context, R Function(T value) selector) {
    try {
      return context.select<T, R>(selector);
    } on ProviderNotFoundException {
      return null;
    }
  }
}

class _ConnectNameTile extends StatelessWidget {
  const _ConnectNameTile();

  @override
  Widget build(BuildContext context) {
    final enabled = context.select<PreferencesProvider, bool>((p) => p.prefs.connectEnabled);
    return enabled ? const ConnectDeviceNameTile() : const SizedBox.shrink();
  }
}

// ── 播放 ────────────────────────────────────────────────────────────────

class _AutoplayTile extends StatelessWidget {
  const _AutoplayTile();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final playback = context.read<PlaybackProvider>();
    final value = context.select<PlaybackProvider, bool>((p) => p.autoplay);
    return SettingsSwitchTile(
      title: l10n.settingsAutoplay,
      subtitle: l10n.settingsAutoplaySubtitle,
      value: value,
      onChanged: playback.setAutoplay,
    );
  }
}

class _NormalizeTile extends StatelessWidget {
  const _NormalizeTile();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final playback = context.read<PlaybackProvider>();
    final value = context.select<PlaybackProvider, bool>((p) => p.normalizeVolume);
    return SettingsSwitchTile(
      title: l10n.settingsNormalize,
      subtitle: l10n.settingsNormalizeSubtitle,
      value: value,
      onChanged: playback.setNormalizeVolume,
    );
  }
}

/// 偏好里的一个布尔开关（读写 [AppPreferences] 同名字段）。
class _PrefSwitch extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool Function(AppPreferences p) read;
  final AppPreferences Function(AppPreferences p, bool v) write;

  const _PrefSwitch({required this.title, this.subtitle, required this.read, required this.write});

  @override
  Widget build(BuildContext context) {
    final provider = context.read<PreferencesProvider>();
    final value = context.select<PreferencesProvider, bool>((p) => read(p.prefs));
    return SettingsSwitchTile(
      title: title,
      subtitle: subtitle,
      value: value,
      onChanged: (v) => provider.update(write(provider.prefs, v)),
    );
  }
}

class _CanvasTile extends StatelessWidget {
  const _CanvasTile();

  @override
  Widget build(BuildContext context) => _PrefSwitch(
    title: context.l10n.settingsCanvas,
    subtitle: context.l10n.settingsCanvasSubtitle,
    read: (p) => p.canvasEnabled,
    write: (p, v) => p.copyWith(canvasEnabled: v),
  );
}

class _SwipePlayNextTile extends StatelessWidget {
  const _SwipePlayNextTile();

  @override
  Widget build(BuildContext context) => _PrefSwitch(
    title: context.l10n.settingsSwipePlayNext,
    subtitle: context.l10n.settingsSwipePlayNextSubtitle,
    read: (p) => p.swipeToPlayNext,
    write: (p, v) => p.copyWith(swipeToPlayNext: v),
  );
}

class _SwipeLibraryTile extends StatelessWidget {
  const _SwipeLibraryTile();

  @override
  Widget build(BuildContext context) => _PrefSwitch(
    title: context.l10n.settingsSwipeLibrary,
    subtitle: context.l10n.settingsSwipeLibrarySubtitle,
    read: (p) => p.swipeToLibrary,
    write: (p, v) => p.copyWith(swipeToLibrary: v),
  );
}

// ── 歌词 ────────────────────────────────────────────────────────────────

class _RichLyricsTile extends StatelessWidget {
  const _RichLyricsTile();

  @override
  Widget build(BuildContext context) => _PrefSwitch(
    title: context.l10n.lyricsRichFeatureTitle,
    subtitle: context.l10n.lyricsRichFeatureSubtitle,
    read: (p) => p.richLyricsEnabled,
    write: (p, v) => p.copyWith(richLyricsEnabled: v),
  );
}

/// 逐字扫光只在富歌词打开时有意义，跟设置页一样随总开关出现。
class _KaraokeTile extends StatelessWidget {
  const _KaraokeTile();

  @override
  Widget build(BuildContext context) {
    final rich = context.select<PreferencesProvider, bool>((p) => p.prefs.richLyricsEnabled);
    if (!rich) return const SizedBox.shrink();
    return _PrefSwitch(
      title: context.l10n.lyricsKaraokeTitle,
      subtitle: context.l10n.lyricsKaraokeSubtitle,
      read: (p) => p.lyricsKaraoke,
      write: (p, v) => p.copyWith(lyricsKaraoke: v),
    );
  }
}

class _BilingualTile extends StatelessWidget {
  const _BilingualTile();

  @override
  Widget build(BuildContext context) => _PrefSwitch(
    title: context.l10n.settingsLyricsBilingual,
    subtitle: context.l10n.settingsLyricsBilingualSubtitle,
    read: (p) => p.lyricsBilingual,
    write: (p, v) => p.copyWith(lyricsBilingual: v),
  );
}

class _AutoTranslateTile extends StatelessWidget {
  const _AutoTranslateTile();

  @override
  Widget build(BuildContext context) => _PrefSwitch(
    title: context.l10n.settingsLyricsAutoTranslate,
    subtitle: context.l10n.settingsLyricsAutoTranslateSubtitle,
    read: (p) => p.lyricsAutoTranslate,
    write: (p, v) => p.copyWith(lyricsAutoTranslate: v),
  );
}

// ── 这台设备 ────────────────────────────────────────────────────────────

class _TaskbarLyricsTile extends StatelessWidget {
  const _TaskbarLyricsTile();

  @override
  Widget build(BuildContext context) => _PrefSwitch(
    title: context.l10n.settingsTaskbarLyrics,
    subtitle: context.l10n.settingsTaskbarLyricsSubtitle,
    read: (p) => p.taskbarLyrics,
    write: (p, v) => p.copyWith(taskbarLyrics: v),
  );
}

class _CloseToTrayTile extends StatelessWidget {
  const _CloseToTrayTile();

  @override
  Widget build(BuildContext context) => _PrefSwitch(
    title: context.l10n.settingsCloseToTray,
    subtitle: context.l10n.settingsCloseToTraySubtitle,
    read: (p) => p.closeToTray,
    write: (p, v) => p.copyWith(closeToTray: v),
  );
}

class _RememberWindowTile extends StatelessWidget {
  const _RememberWindowTile();

  @override
  Widget build(BuildContext context) => _PrefSwitch(
    title: context.l10n.settingsRememberWindow,
    subtitle: context.l10n.settingsRememberWindowSubtitle,
    read: (p) => p.rememberWindow,
    write: (p, v) => p.copyWith(rememberWindow: v),
  );
}

/// 蓝牙（车机）歌词：选了「车载设备 / 所有设备」而还没有蓝牙权限时，顺手请求一次。
/// 手动加入设备、附带译文等细项留在设置页。
class _BluetoothLyricsTile extends StatelessWidget {
  final LyricMetadataControls controls;

  const _BluetoothLyricsTile({required this.controls});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final provider = context.read<PreferencesProvider>();
    final mode = context.select<PreferencesProvider, BluetoothLyricsMode>((p) => p.prefs.bluetoothLyrics);
    return SettingsTile(
      title: l10n.settingsBluetoothLyrics,
      subtitle: l10n.settingsBluetoothLyricsSubtitle,
      below: SettingsMenuField<BluetoothLyricsMode>(
        semanticLabel: l10n.settingsBluetoothLyrics,
        icon: Icons.bluetooth_audio_rounded,
        value: mode,
        options: [
          SettingsMenuOption(value: BluetoothLyricsMode.off, label: l10n.bluetoothLyricsOff),
          SettingsMenuOption(value: BluetoothLyricsMode.car, label: l10n.bluetoothLyricsCar),
          SettingsMenuOption(value: BluetoothLyricsMode.all, label: l10n.bluetoothLyricsAll),
        ],
        onChanged: (v) async {
          provider.update(provider.prefs.copyWith(bluetoothLyrics: v));
          if (v == BluetoothLyricsMode.off) return;
          if (!await controls.hasBluetoothPermission()) {
            await controls.requestBluetoothPermission();
          }
        },
      ),
    );
  }
}

/// 歌词对齐：左对齐 / 居中，和设置「歌词」里同一项。
class _LyricsAlignTile extends StatelessWidget {
  const _LyricsAlignTile();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final provider = context.read<PreferencesProvider>();
    final align = context.select<PreferencesProvider, LyricsAlign>((p) => p.prefs.lyricsAlign);
    return SettingsTile(
      title: l10n.settingsLyricsAlign,
      below: SettingsSegmented<LyricsAlign>(
        values: LyricsAlign.values,
        labelOf: (v) => v == LyricsAlign.left ? l10n.settingsLyricsAlignLeft : l10n.settingsLyricsAlignCenter,
        selected: align,
        onChanged: (v) => provider.update(provider.prefs.copyWith(lyricsAlign: v)),
      ),
    );
  }
}

/// 歌词字号：和设置「歌词」里同一个滑块。
class _LyricsSizeTile extends StatelessWidget {
  const _LyricsSizeTile();

  @override
  Widget build(BuildContext context) {
    final provider = context.read<PreferencesProvider>();
    final scale = context.select<PreferencesProvider, double>((p) => p.prefs.lyricsScale);
    return SettingsSliderTile(
      title: context.l10n.settingsLyricsSize,
      value: scale,
      min: AppPreferences.minLyricsScale,
      max: AppPreferences.maxLyricsScale,
      divisions: 12,
      minIcon: Icons.text_decrease_rounded,
      maxIcon: Icons.text_increase_rounded,
      labelOf: (v) => '${(v * 100).round()}%',
      onChanged: (v) => provider.update(provider.prefs.copyWith(lyricsScale: v)),
    );
  }
}

/// 歌词来源排序：和设置「歌词」里同一个拖动列表，越靠前越优先。
class _LyricsSourceOrderTile extends StatelessWidget {
  const _LyricsSourceOrderTile();

  @override
  Widget build(BuildContext context) {
    final provider = context.read<PreferencesProvider>();
    final prefs = context.select<PreferencesProvider, AppPreferences>((p) => p.prefs);
    return LyricsSourceOrderTile(
      key: const ValueKey('onboarding-lyrics-source-order'),
      order: prefs.lyricsSourceOrder,
      lrclibEnabled: prefs.lyricsFallback,
      showAmllTtml: prefs.richLyricsEnabled,
      onChanged: (order) => provider.update(provider.prefs.copyWith(lyricsSourceOrder: order)),
    );
  }
}
