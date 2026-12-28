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

/// Localized texts of the icon menu.
@immutable
class IconMenuLabels {
  final String playPause;
  final String next;
  final String previous;
  final String recent;

  const IconMenuLabels({
    required this.playPause,
    required this.next,
    required this.previous,
    required this.recent,
  });

  @override
  bool operator ==(Object other) =>
      other is IconMenuLabels &&
      other.playPause == playPause &&
      other.next == next &&
      other.previous == previous &&
      other.recent == recent;

  @override
  int get hashCode => Object.hash(playPause, next, previous, recent);
}

/// The menu on the app's own icon: jump list on Windows, Dock menu on macOS.
///
/// Holds playback commands plus the playlists, albums and artists that were
/// played last. The recent ones are stored per account, so signing in as
/// someone else never shows them. Native side: `windows/runner/jump_list.cpp`
/// and `macos/Runner/DockMenu.swift`, channel `flutify/icon_menu`.
class IconMenu {
  static const int maxRecents = 8;
  static const MethodChannel _channel = MethodChannel('flutify/icon_menu');

  final PreferencesStore _store;

  bool _enabled = false;
  String? _account;
  IconMenuLabels? _labels;
  List<IconMenuEntry> _recents = const [];
  PlaybackContext? _lastContext;

  /// What native shows now, to skip updates that change nothing.
  String? _pushed;

  IconMenu(this._store);

  static bool get supported =>
      !kIsWeb && (Platform.isWindows || Platform.isMacOS);

  List<IconMenuEntry> get recents => _recents;

  /// Applies the switch, language and signed-in account. Turning it off or
  /// signing out ([account] is null) also empties the stored list; an empty
  /// [account] means that its name isn't known yet.
  void configure({
    required bool enabled,
    required String? account,
    required IconMenuLabels labels,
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
    _labels = labels;
    _push();
  }

  /// Called whenever playback state changes; only a new source matters.
  void onPlaybackContext(PlaybackContext context) {
    if (context == _lastContext) return;
    _lastContext = context;
    if (_add(context)) _push();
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
    final labels = _labels;
    if (labels == null) return;
    Object entry(String uri, String label) => {'uri': uri, 'label': label};
    final arguments = {
      'enabled': _enabled,
      'recentTitle': labels.recent,
      'commands': [
        if (_enabled) ...[
          entry(AppCommand.toggle.uri, labels.playPause),
          entry(AppCommand.next.uri, labels.next),
          entry(AppCommand.previous.uri, labels.previous),
        ],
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
      // Ignore
    } on PlatformException catch (e) {
      debugPrint('[icon-menu] 更新失败：${e.message}');
    }
  }
}
