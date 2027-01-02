import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/platform/tv_mode.dart';
import '../../../../l10n/l10n.dart';
import '../../../../models/app_preferences.dart';
import '../../../../models/platform_features.dart';
import '../../../../providers/preferences_provider.dart';
import '../../../../services/lyric_bridge/lyric_bridge_channel.dart';
import '../../../../services/lyric_bridge/lyric_metadata_controls.dart';
import '../../../widgets/app_button.dart';
import '../widgets/settings_menu_field.dart';
import '../widgets/settings_section.dart';

/// Car and status bar lyrics (Android): Bluetooth lyrics (the car head unit
/// shows the current lyric line), Flyme status bar lyrics and live lyrics
/// (Android 16, iOS 17).
///
/// The whole group is hidden without [LyricMetadataControls] (non-Android,
/// tests).
class ExternalLyricsSection extends StatefulWidget {
  const ExternalLyricsSection({super.key});

  /// For the car and the phone's status bar: nothing of it is on a TV.
  static bool available(BuildContext context) =>
      !TvMode.isActive && _controlsOf(context) != null;

  /// Name of the group: iOS has nothing for cars here.
  static String title(BuildContext context) =>
      _controlsOf(context)?.hasBluetooth ?? true
      ? context.l10n.settingsExternalLyricsSection
      : context.l10n.settingsLockScreenLyricsSection;

  static LyricMetadataControls? _controlsOf(BuildContext context) {
    try {
      return context.read<LyricMetadataControls?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  @override
  State<ExternalLyricsSection> createState() => _ExternalLyricsSectionState();
}

class _ExternalLyricsSectionState extends State<ExternalLyricsSection>
    with WidgetsBindingObserver {
  LyricMetadataControls? _controls;
  bool _permission = true;

  @override
  void initState() {
    super.initState();
    _controls = ExternalLyricsSection._controlsOf(context);
    if (_controls == null) return;
    WidgetsBinding.instance.addObserver(this);
    unawaited(_recheck());
  }

  @override
  void dispose() {
    if (_controls != null) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Re-checks permissions and refreshes the device list when returning from
  /// the system permission page.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_recheck());
  }

  Future<void> _recheck() async {
    final controls = _controls;
    if (controls == null) return;
    unawaited(controls.recheckLiveLyrics());
    if (!controls.hasBluetooth) return;
    final granted = await controls.hasBluetoothPermission();
    if (!mounted) return;
    setState(() => _permission = granted);
    if (granted) await controls.reloadDevices();
  }

  @override
  Widget build(BuildContext context) {
    if (TvMode.isActive) return const SizedBox.shrink();
    final controls = _controls;
    if (controls == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final provider = context.read<PreferencesProvider>();
    final prefs = context.select<PreferencesProvider, AppPreferences>(
      (p) => p.prefs,
    );
    void update(AppPreferences Function(AppPreferences p) change) =>
        provider.update(change(provider.prefs));

    final enabled = prefs.bluetoothLyrics != BluetoothLyricsMode.off;
    return SettingsSection(
      title: ExternalLyricsSection.title(context),
      children: [
        if (controls.hasBluetooth)
          SettingsTile(
            title: l10n.settingsBluetoothLyrics,
            subtitle: l10n.settingsBluetoothLyricsSubtitle,
            below: SettingsMenuField<BluetoothLyricsMode>(
              semanticLabel: l10n.settingsBluetoothLyrics,
              icon: Icons.bluetooth_audio_rounded,
              value: prefs.bluetoothLyrics,
              options: [
                SettingsMenuOption(
                  value: BluetoothLyricsMode.off,
                  label: l10n.bluetoothLyricsOff,
                ),
                SettingsMenuOption(
                  value: BluetoothLyricsMode.car,
                  label: l10n.bluetoothLyricsCar,
                ),
                SettingsMenuOption(
                  value: BluetoothLyricsMode.all,
                  label: l10n.bluetoothLyricsAll,
                ),
              ],
              onChanged: (v) => update((p) => p.copyWith(bluetoothLyrics: v)),
            ),
          ),
        if (enabled) ...[
          SettingsSwitchTile(
            title: l10n.settingsBluetoothLyricsTranslation,
            subtitle: l10n.settingsBluetoothLyricsTranslationSubtitle,
            value: prefs.bluetoothLyricsTranslation,
            onChanged: (v) =>
                update((p) => p.copyWith(bluetoothLyricsTranslation: v)),
          ),
          if (!_permission)
            SettingsTile(
              title: l10n.settingsBluetoothPermission,
              subtitle: l10n.settingsBluetoothPermissionSubtitle,
              trailing: AppButton.text(
                onPressed: () =>
                    unawaited(controls.requestBluetoothPermission()),
                child: Text(l10n.settingsBluetoothPermissionGrant),
              ),
            )
          else
            ValueListenableBuilder<List<BluetoothAudioDevice>>(
              valueListenable: controls.connectedDevices,
              builder: (context, devices, _) => _DeviceList(
                devices: devices,
                mode: prefs.bluetoothLyrics,
                manual: prefs.bluetoothLyricsDevices,
                onToggle: (address, on) => update((p) {
                  final next = {...p.bluetoothLyricsDevices};
                  on ? next.add(address) : next.remove(address);
                  return p.copyWith(bluetoothLyricsDevices: next.toList());
                }),
              ),
            ),
        ],
        ValueListenableBuilder<bool>(
          valueListenable: controls.flyme,
          builder: (context, flyme, _) => flyme
              ? SettingsSwitchTile(
                  title: l10n.settingsFlymeLyrics,
                  subtitle: l10n.settingsFlymeLyricsSubtitle,
                  value: prefs.flymeStatusBarLyrics,
                  onChanged: (v) =>
                      update((p) => p.copyWith(flymeStatusBarLyrics: v)),
                )
              : const SizedBox.shrink(),
        ),
        ValueListenableBuilder(
          valueListenable: controls.liveLyrics,
          builder: (context, status, _) =>
              status == LiveLyricsStatus.unsupported
              ? const SizedBox.shrink()
              : SettingsSwitchTile(
                  title: controls.hasBluetooth
                      ? l10n.settingsLiveLyrics
                      : l10n.settingsIslandLyrics,
                  subtitle: controls.hasBluetooth
                      ? l10n.settingsLiveLyricsSubtitle
                      : l10n.settingsIslandLyricsSubtitle,
                  value: prefs.platformFeatures.liveLyrics,
                  onChanged: (v) {
                    update(
                      (p) => p.copyWith(
                        platformFeatures: p.platformFeatures.copyWith(
                          liveLyrics: v,
                        ),
                      ),
                    );
                    if (v && status == LiveLyricsStatus.blocked) {
                      unawaited(controls.allowLiveLyrics());
                    }
                  },
                ),
        ),
        if (prefs.platformFeatures.liveLyrics && !controls.hasBluetooth)
          ValueListenableBuilder(
            valueListenable: controls.liveLyrics,
            builder: (context, status, _) => status == LiveLyricsStatus.ready
                ? _IslandLyricsStyle(
                    features: prefs.platformFeatures,
                    onChanged: (v) =>
                        update((p) => p.copyWith(platformFeatures: v)),
                  )
                : const SizedBox.shrink(),
          ),
        if (prefs.platformFeatures.liveLyrics)
          ValueListenableBuilder(
            valueListenable: controls.liveLyrics,
            builder: (context, status, _) => status == LiveLyricsStatus.blocked
                ? SettingsTile(
                    title: l10n.settingsLiveLyricsBlocked,
                    subtitle: controls.hasBluetooth
                        ? l10n.settingsLiveLyricsBlockedSubtitle
                        : l10n.settingsIslandLyricsBlockedSubtitle,
                    trailing: AppButton.text(
                      onPressed: () => unawaited(controls.allowLiveLyrics()),
                      child: Text(l10n.settingsBluetoothPermissionGrant),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
      ],
    );
  }
}

/// How the lock screen card of the lyrics looks (iOS).
class _IslandLyricsStyle extends StatelessWidget {
  final PlatformFeatures features;
  final ValueChanged<PlatformFeatures> onChanged;

  const _IslandLyricsStyle({required this.features, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSwitchTile(
          title: l10n.settingsIslandLyricsTransparent,
          subtitle: l10n.settingsIslandLyricsTransparentSubtitle,
          value: features.liveLyricsTransparent,
          onChanged: (v) =>
              onChanged(features.copyWith(liveLyricsTransparent: v)),
        ),
        SettingsSwitchTile(
          title: l10n.settingsIslandLyricsProgress,
          subtitle: l10n.settingsIslandLyricsProgressSubtitle,
          value: features.liveLyricsProgress,
          onChanged: (v) => onChanged(features.copyWith(liveLyricsProgress: v)),
        ),
      ],
    );
  }
}

/// Currently connected Bluetooth audio devices: car devices apply
/// automatically; under [BluetoothLyricsMode.car] other devices can be added
/// manually.
class _DeviceList extends StatelessWidget {
  final List<BluetoothAudioDevice> devices;
  final BluetoothLyricsMode mode;
  final List<String> manual;
  final void Function(String address, bool on) onToggle;

  const _DeviceList({
    required this.devices,
    required this.mode,
    required this.manual,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (devices.isEmpty) {
      return SettingsTile(
        title: l10n.settingsBluetoothDevices,
        subtitle: l10n.settingsBluetoothDevicesEmpty,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final device in devices) _tile(context, device)],
    );
  }

  Widget _tile(BuildContext context, BluetoothAudioDevice device) {
    final l10n = context.l10n;
    final name = device.name.isEmpty
        ? l10n.bluetoothDeviceUnnamed
        : device.name;
    // "All devices" or a car device: always applies, so only show the status
    final automatic = mode == BluetoothLyricsMode.all || device.isCar;
    if (automatic) {
      return SettingsTile(
        title: name,
        subtitle: device.isCar
            ? l10n.bluetoothDeviceCar
            : l10n.bluetoothDeviceAll,
        trailing: Icon(
          Icons.check_circle_rounded,
          color: Theme.of(context).colorScheme.primary,
        ),
      );
    }
    return SettingsSwitchTile(
      title: name,
      subtitle: l10n.bluetoothDeviceManual,
      value: manual.contains(device.address),
      onChanged: (v) => onToggle(device.address, v),
    );
  }
}
