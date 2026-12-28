import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../models/app_command.dart';
import '../../models/playback_context.dart';
import '../../models/share_target.dart';
import '../storage/preferences_store.dart';

/// One entry of the icon menu. [uri] is an [AppCommand] or a `spotify:` link
/// and comes back over `flutify/protocol` when the entry is chosen.
typedef IconMenuEntry = ({String uri, String label});

/// The menu on the app's own icon: jump list on Windows, Dock menu on macOS,
/// app shortcuts (long press) on Android and iOS.
///
/// Holds commands plus the playlists, albums and artists that were
/// played last. The recent ones are stored per account, so signing in as
/// someone else never shows them. Native side: `windows/runner/jump_list.cpp`,
/// `macos/Runner/DockMenu.swift`, `AppShortcuts.kt` and
/// `ios/Runner/PlatformFeatures.swift`, channel `flutify/icon_menu`.
class IconMenu {
  static const int maxRecents = 8;
  static const MethodChannel _channel = MethodChannel('flutify/icon_menu');

  final PreferencesStore _store;

  bool _enabled = false;
  String? _account;
  Map<AppCommand, String>? _commands;
  String _recentTitle = '';
  List<IconMenuEntry> _recents = const [];
  PlaybackContext? _lastContext;

  /// What native shows now, to skip updates that change nothing.
  String? _pushed;

  IconMenu(this._store);

  static bool get supported =>
      !kIsWeb &&
      (Platform.isWindows ||
          Platform.isMacOS ||
          Platform.isAndroid ||
          Platform.isIOS);

  List<IconMenuEntry> get recents => _recents;

  /// Applies the switch, signed-in account, and the [commands] of this
  /// platform with their localized names. Turning it off or
  /// signing out ([account] is null) also empties the stored list; an empty
  /// [account] means that its name isn't known yet.
  void configure({
    required bool enabled,
    required String? account,
    required Map<AppCommand, String> commands,
    required String recentTitle,
  }) {
    if (account != _account || enabled != _enabled) {
      _account = account;
      _enabled = enabled;
      if (enabled && account != null) {
        _recents = account.isEmpty ? const [] : _load(account);
      } else {
        _recents = const [];
        _save();
      }
      final context = _lastContext;
      if (context != null) _add(context);
    }
    _commands = commands;
    _recentTitle = recentTitle;
    _push();
  }

  /// Called whenever playback state changes; only a new source matters.
  void onPlaybackContext(PlaybackContext context) {
    if (context == _lastContext) return;
    _lastContext = context;
    if (_add(context)) _push();
  }

  /// Sends the menu again if nothing took it the last time.
  void retry() {
    if (_pushed == null) _push();
  }

  bool _add(PlaybackContext context) {
    if (!_enabled || (_account ?? '').isEmpty || context.name.isEmpty) {
      return false;
    }
    switch (context.kind) {
      case PlaybackContextKind.playlist ||
          PlaybackContextKind.album ||
          PlaybackContextKind.artist:
        break;
      default:
        return false;
    }
    final link = SpotifyLink.parse(context.uri);
    if (link == null) return false;
    final entry = (uri: link.uri, label: context.name);
    if (_recents.firstOrNull == entry) return false;
    _recents = [
      entry,
      ..._recents.where((r) => r.uri != entry.uri),
    ].take(maxRecents).toList(growable: false);
    _save();
    return true;
  }

  List<IconMenuEntry> _load(String account) {
    try {
      final json = jsonDecode(_store.iconMenuRecentsJson);
      if (json is! Map || json['account'] != account) return const [];
      return [
        for (final item in json['items'] as List)
          if (item case {'uri': final String uri, 'label': final String label})
            (uri: uri, label: label),
      ].take(maxRecents).toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  void _save() => _store.setIconMenuRecentsJson(
    _recents.isEmpty
        ? ''
        : jsonEncode({
            'account': _account,
            'items': [
              for (final r in _recents) {'uri': r.uri, 'label': r.label},
            ],
          }),
  );

  void _push() {
    final commands = _commands;
    if (commands == null) return;
    Object entry(String uri, String label) => {'uri': uri, 'label': label};
    final arguments = {
      'enabled': _enabled,
      'recentTitle': _recentTitle,
      'commands': [
        if (_enabled)
          for (final c in commands.entries) entry(c.key.uri, c.value),
      ],
      'recents': [for (final r in _recents) entry(r.uri, r.label)],
    };
    final key = jsonEncode(arguments);
    if (key == _pushed) return;
    _pushed = key;
    unawaited(_invoke(arguments));
  }

  /// An older runner or a refusal by the system only means no menu.
  Future<void> _invoke(Object arguments) async {
    try {
      final removed = await _channel.invokeListMethod<String>(
        'update',
        arguments,
      );
      // Windows lets the user remove single entries; those stay away until
      // they are played again
      if (removed == null || removed.isEmpty) return;
      final kept = _recents.where((r) => !removed.contains(r.uri)).toList();
      if (kept.length == _recents.length) return;
      _recents = kept;
      _save();
    } on MissingPluginException {
      // No screen yet (playback started from a headset button), or an older
      // runner: [retry] tries again when the app is opened
      _pushed = null;
    } on PlatformException catch (e) {
      debugPrint('[icon-menu] 更新失败：${e.message}');
    }
  }
}
