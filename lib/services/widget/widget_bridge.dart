import 'dart:async';

import 'package:flutter/services.dart';

import '../../models/app_preferences.dart';
import '../media_controls/system_media_controls.dart';

/// Home-screen widget style; [id] matches the contract of the native
/// WidgetBridgePlugin.requestPin.
enum HomeWidgetStyle {
  nowPlaying('nowPlaying'),
  albumCard('albumCard'),
  cover('cover'),
  upNext('upNext');

  const HomeWidgetStyle(this.id);
  final String id;
}

/// Home-screen widget bridge: pushes playback state to the native widgets over a
/// MethodChannel (Glance on Android, WidgetKit on iOS 17+, ArkTS cards on
/// HarmonyOS).
///
/// The native side stores the state and refreshes the widget. On other
/// platforms, or when the native plugin is not registered, invokeMethod
/// throws [PlatformException] / [MissingPluginException] and we degrade
/// silently: the widget is a display extra and must not affect the main
/// playback flow.
///
/// On a track change the cover has to be downloaded to disk first: if it
/// arrives within [coverWait] it is sent along with the text; otherwise the
/// text goes first (the widget switches the title right away and shows a
/// placeholder cover) and the cover follows once ready. Each cover URL is
/// resolved only once, and new [update]s in the meantime (play / pause, etc.)
/// reuse the same resolution; an older push superseded by a newer one is not
/// sent, to avoid out-of-order overwrites.
class WidgetBridge {
  static const MethodChannel _ch = MethodChannel('flutify/widget_bridge');

  static const Duration coverWait = Duration(milliseconds: 600);
  static const Duration coverTimeout = Duration(seconds: 5);

  /// Remote cover URL -> local file path; the same resolver injected into
  /// SystemMediaControls.
  final Future<String?> Function(String url) artworkFile;

  /// The widget's "up next" list had item `index` tapped (the track id is
  /// used to check the queue has not changed); returns whether playback
  /// started.
  Future<bool> Function(int index, String trackId)? onPlayQueueItem;

  /// A playback button of a widget was pressed. HarmonyOS only: on Android
  /// the buttons are media keys, on iOS they are links.
  void Function(MediaButton button)? onButton;

  /// Whether the app can offer to add a widget itself; on iOS only the person
  /// can, from the home screen.
  final bool canPin;

  int _generation = 0;
  String? _localeTag;
  String? _coverUrl;
  Future<String?>? _cover;

  WidgetBridge({required this.artworkFile, this.canPin = true}) {
    _ch.setMethodCallHandler(_handleCall);
  }

  Future<void> update(MediaTrackInfo track, MediaPlaybackInfo playback) async {
    final generation = ++_generation;
    final cover = _resolveCover(track.artUrl);
    String? coverPath;
    var pending = false;
    if (cover != null) {
      try {
        coverPath = await cover.timeout(coverWait);
      } on TimeoutException {
        pending = true;
      } catch (_) {}
    }
    if (generation != _generation) return;
    await _send(track, playback, coverPath);
    if (!pending) return;
    try {
      coverPath = await cover!.timeout(coverTimeout - coverWait);
    } catch (_) {
      return;
    }
    if (generation != _generation || coverPath == null) return;
    await _send(track, playback, coverPath);
  }

  /// "From xx" and the next few tracks; callers need not push again when the
  /// content is unchanged.
  Future<void> updateQueue(String contextName, List<MediaTrackInfo> next) =>
      _invoke('queue', {
        'context': contextName,
        'items': [
          for (final t in next)
            {'id': t.id, 'title': t.title, 'artist': t.artist},
        ],
      });

  /// Says that the callbacks are set. On HarmonyOS a card can start the app to
  /// play something, and that press is kept until now.
  Future<void> ready() => _invoke('ready');

  Future<void> clear() {
    ++_generation;
    return _invoke('clear');
  }

  /// Syncs the in-app language to Android's per-app language (13+) so the
  /// widget text switches with it; the same value is not sent twice.
  ///
  /// The name / description in the launcher's widget list are read by the
  /// launcher in the system language and are not affected by this.
  Future<void> syncLanguage(AppLanguage language) {
    final tag = switch (language) {
      AppLanguage.system => '',
      AppLanguage.zh => 'zh-CN',
      AppLanguage.zhHant => 'zh-TW',
      AppLanguage.en => 'en',
      AppLanguage.ja => 'ja',
    };
    if (tag == _localeTag) return Future.value();
    _localeTag = tag;
    return _invoke('setLocale', tag);
  }

  /// Asks the launcher to add a [style] widget (the system then shows a
  /// confirmation dialog); returns false if the launcher does not support it
  /// or it fails.
  ///
  /// On HyperOS, classic widgets are hidden in the "Android widgets" section
  /// at the bottom of the widget list, so this is a more direct way to add
  /// one.
  Future<bool> requestPin(HomeWidgetStyle style) async {
    try {
      return await _ch.invokeMethod<bool>('requestPin', style.id) ?? false;
    } on PlatformException catch (_) {
      return false;
    } on MissingPluginException catch (_) {
      return false;
    }
  }

  Future<String?>? _resolveCover(String url) {
    if (url.isEmpty) return null;
    if (url == _coverUrl && _cover != null) return _cover;
    _coverUrl = url;
    final future = artworkFile(url).then<String?>(
      (path) => path == null || path.isEmpty ? null : path,
      onError: (Object _) {
        // Failures are not cached: retry on the next push (e.g. play /
        // pause).
        if (_coverUrl == url) _cover = null;
        return null;
      },
    );
    return _cover = future;
  }

  Future<void> _send(
    MediaTrackInfo track,
    MediaPlaybackInfo playback,
    String? coverPath,
  ) => _invoke('update', {
    'id': track.id,
    'title': track.title,
    'artist': track.artist,
    'album': track.album,
    'durationMs': track.duration.inMilliseconds,
    'isPlaying': playback.playing,
    'isBuffering': playback.buffering,
    'coverPath': coverPath,
  });

  Future<void> _invoke(String method, [Object? arguments]) async {
    try {
      await _ch.invokeMethod(method, arguments);
    } on PlatformException catch (_) {
    } on MissingPluginException catch (_) {}
  }

  Future<Object?> _handleCall(MethodCall call) async {
    if (call.method == 'button') {
      final button = MediaButton.values
          .where((b) => b.name == call.arguments)
          .firstOrNull;
      if (button != null) onButton?.call(button);
      return null;
    }
    if (call.method != 'playQueueItem') return null;
    final args = call.arguments;
    if (args is! Map) return false;
    final index = args['index'];
    final id = args['id'];
    final handler = onPlayQueueItem;
    if (handler == null || index is! int || id is! String) return false;
    return handler(index, id);
  }
}
