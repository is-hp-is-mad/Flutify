import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/watch_feed.dart';
import '../media_controls/media_controls_sync.dart';
import '../media_controls/system_media_controls.dart';
import 'preview_player.dart';

/// The discovery feed's clip as the system sees it: while a feed is on screen,
/// the system media card, the taskbar lyrics and everything else attached to
/// [MediaControlsSync] show the current item, and their buttons act on the
/// feed.
///
/// Each feed page has one. It is [open] while the page is on top; the page says
/// which item is current ([show]), the rest comes from the clip's player.
///
/// The feed mutes rather than pauses, on screen as well as with media keys, so
/// "pause" mutes the clip and "play" brings the sound back. Unless it [pauses].
class WatchFeedMediaSource extends ChangeNotifier implements WatchFeedSource {
  WatchFeedMediaSource(this._player, {this.pauses = false}) {
    _player.addListener(_onPlayer);
  }

  final WatchFeedPreviewPlayer _player;

  /// "Pause" pauses the clip. For a TV: a remote control has its own key to
  /// mute, and its pause key does what OK does on the page.
  final bool pauses;

  WatchFeedItem? _item;
  String _badge = '';
  String _fallbackTitle = '';
  VoidCallback? _onPrevious;
  VoidCallback? _onNext;
  bool _foreground = true;
  bool _switching = false;

  void _onPlayer() {
    if (!_switching) notifyListeners();
  }

  /// The page is on top from now on.
  void open() => MediaControlsSync.openWatchFeed(this);

  /// Another page is on top of it.
  void close() => MediaControlsSync.closeWatchFeed(this);

  /// Clips stop while the app is in the background. What the system shows there
  /// is the queue's song, so that "play" on the lock screen plays music.
  set foreground(bool value) {
    if (value == _foreground) return;
    _foreground = value;
    notifyListeners();
  }

  /// [item] is current. [onPrevious] / [onNext] are null at either end of the
  /// feed; [badge] says where the clip comes from. [start] is called to switch
  /// the player over, so that item and clip change as one: in between, the
  /// system would be told that nothing plays.
  void show(
    WatchFeedItem item, {
    required String badge,
    String fallbackTitle = '',
    VoidCallback? onPrevious,
    VoidCallback? onNext,
    VoidCallback? start,
  }) {
    _item = item;
    _badge = badge;
    _fallbackTitle = fallbackTitle;
    _onPrevious = onPrevious;
    _onNext = onNext;
    _switching = true;
    start?.call();
    _switching = false;
    notifyListeners();
  }

  /// The feed the current item belongs to was left and the next one is still
  /// loading: the clip plays on, but there is nowhere to go from it.
  void unlink() {
    _onPrevious = null;
    _onNext = null;
    notifyListeners();
  }

  /// Whether the player has the current item's clip. Items without a clip are
  /// shown too, silent.
  bool get _loaded {
    final url = _item?.audio?.url;
    return url != null && url == _player.currentUrl;
  }

  @override
  Listenable get changes => this;

  @override
  ValueListenable<Duration> get position => _player.position;

  @override
  bool get active => _foreground && _item != null;

  @override
  bool get running => _loaded && (_player.isPlaying || _player.isLoading);

  @override
  MediaTrackInfo? get track {
    final item = _item;
    if (item == null) return null;
    final row = item.entityRow;
    final track = item.playableTrack;
    final artist = _firstOf([track?.artistNames, item.creator?.name]);
    return MediaTrackInfo(
      // Never a song's own id: lyrics are kept by it
      id: 'watch-feed:${item.id}',
      title: _firstOf([row?.title, track?.name, _fallbackTitle]),
      artist: artist.isEmpty ? _badge : '$_badge · $artist',
      album: track?.album?.name ?? '',
      artUrl: _firstOf([row?.imageUrl, item.visual.imageUrl]),
      duration: _loaded ? _player.duration : Duration.zero,
      preview: true,
    );
  }

  static String _firstOf(List<String?> texts) => texts
      .whereType<String>()
      .firstWhere((text) => text.isNotEmpty, orElse: () => '');

  @override
  MediaPlaybackInfo get playbackInfo => MediaPlaybackInfo(
    playing: running && !_player.muted,
    buffering: _loaded && _player.isLoading,
    position: _loaded ? _player.position.value : Duration.zero,
    canNext: _onNext != null,
    canPrevious: _onPrevious != null,
    muted: pauses ? null : _player.muted,
  );

  @override
  bool handle(MediaControlEvent event) {
    if (!_foreground) return false;
    switch (event) {
      case MediaSeekEvent(:final position):
        if (_loaded) unawaited(_player.seek(position));
      case MediaButtonEvent(button: MediaButton.next):
        _onNext?.call();
      case MediaButtonEvent(button: MediaButton.previous):
        _onPrevious?.call();
      case MediaButtonEvent(button: MediaButton.toggle) when pauses:
        unawaited(_player.toggle());
      case MediaButtonEvent(button: MediaButton.toggle)
          when !playbackInfo.playing:
      case MediaButtonEvent(button: MediaButton.play):
        _player.setMuted(false);
        if (_loaded && !running) unawaited(_player.resume());
      case MediaButtonEvent(
        button: MediaButton.toggle || MediaButton.pause || MediaButton.stop,
      ):
        pauses ? unawaited(_player.pause()) : _player.setMuted(true);
    }
    return true;
  }

  @override
  void dispose() {
    _player.removeListener(_onPlayer);
    // Pages dispose of it while the widget tree is locked, and whoever shows
    // the queue's song again may have to rebuild
    scheduleMicrotask(close);
    super.dispose();
  }
}
