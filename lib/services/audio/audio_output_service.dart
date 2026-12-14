import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:media_kit/media_kit.dart' show AudioDevice;

/// One audio output device on this device.
class AudioOutputDevice {
  /// libmpv device name (e.g. `wasapi/{guid}`); empty string for
  /// [systemDefault].
  final String id;
  final String label;

  const AudioOutputDevice(this.id, this.label);

  static const systemDefault = AudioOutputDevice('', '');

  bool get isSystemDefault => id.isEmpty;
}

/// Low-level ability to list / switch this device's audio outputs;
/// replaceable in tests.
abstract class AudioOutputBackend {
  Future<List<AudioOutputDevice>> list();
  Future<void> select(String id);
}

/// libmpv (just_audio_media_kit, Windows / Linux) output devices.
class MediaKitAudioOutputBackend implements AudioOutputBackend {
  @override
  Future<List<AudioOutputDevice>> list() async {
    final devices = await JustAudioMediaKit.audioDevices();
    return [
      for (final d in devices)
        // Only real devices in "backend/device" form (wasapi/{...},
        // pulse/..., alsa/...); backend defaults like `auto` (system default,
        // shown separately as the first item in the UI) and `openal` are not
        // listed.
        if (d.name.contains('/'))
          AudioOutputDevice(
            d.name,
            d.description.isEmpty ? d.name : d.description,
          ),
    ];
  }

  @override
  Future<void> select(String id) =>
      JustAudioMediaKit.setAudioDevice(id.isEmpty ? null : AudioDevice(id, ''));
}

/// "Local audio devices": like the Spotify desktop client, switches this
/// device's output (speakers / headphones / sound card...) from the device
/// panel.
///
/// Only affects the local playback engine (libmpv on Windows / Linux). The
/// choice is persisted ([onSelected]) and restored from [initial] at
/// startup; if the device no longer exists, it falls back to the system
/// default.
class AudioOutputService extends ChangeNotifier {
  final AudioOutputBackend _backend;

  /// Writes the choice back to settings when it changes.
  final void Function(String id)? onSelected;

  /// When the browser engine (WebView2 EME) produces sound, the output device
  /// is matched by name: the device name is sent down whenever the choice or
  /// the device list changes (empty string = system default).
  final void Function(String label)? labelSink;

  AudioOutputService(
    this._backend, {
    String initial = '',
    this.onSelected,
    this.labelSink,
  }) : _selected = initial,
       _preferred = initial {
    if (initial.isNotEmpty) {
      unawaited(_apply(initial));
      // EME needs the device name: list devices once at startup, then send
      // the resolved name down.
      if (labelSink != null) unawaited(refresh());
    }
  }

  /// Whether the current platform is supported (Windows / Linux use libmpv).
  static bool get platformSupported =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux);

  List<AudioOutputDevice> _devices = const [];
  String _selected;

  /// The user's choice (persisted). When the device is temporarily absent
  /// (e.g. a USB sound card is unplugged), [_selected] temporarily falls back
  /// to the system default while the preference is kept, and it switches
  /// back automatically when the device reappears.
  String _preferred;
  bool _loading = false;

  /// Selectable devices (excluding "System default", which the UI shows
  /// separately).
  List<AudioOutputDevice> get devices => _devices;

  /// The current choice; empty string means system default.
  String get selected => _selected;

  bool get loading => _loading;

  /// Re-lists devices (called when the device panel opens). If the selected
  /// device is temporarily absent, this time falls back to the system default
  /// (the preference is unchanged) and switches back when it reappears.
  Future<void> refresh() async {
    if (_loading) return;
    _loading = true;
    notifyListeners();
    try {
      _devices = await _backend.list();
    } catch (_) {
      _devices = const [];
    }
    _loading = false;
    final available =
        _preferred.isEmpty || _devices.any((d) => d.id == _preferred);
    final target = available ? _preferred : '';
    // If the list is empty (enumeration failed), leave the current output
    // alone.
    if (_devices.isNotEmpty && target != _selected) {
      _selected = target;
      await _apply(target);
    }
    _sendLabel();
    notifyListeners();
  }

  void _sendLabel() {
    final sink = labelSink;
    if (sink == null) return;
    if (_selected.isEmpty) {
      sink('');
      return;
    }
    for (final d in _devices) {
      if (d.id == _selected) {
        sink(d.label);
        return;
      }
    }
    // The device list has not been fetched yet: send after refresh.
  }

  Future<void> select(String id) async {
    if (id == _selected && id == _preferred) return;
    _selected = id;
    _preferred = id;
    notifyListeners();
    onSelected?.call(id);
    _sendLabel();
    await _apply(id);
  }

  Future<void> _apply(String id) async {
    try {
      await _backend.select(id);
    } catch (e) {
      debugPrint('[audio-output] 切换输出设备失败：$e');
    }
  }
}
