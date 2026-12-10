import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../models/artist.dart';
import '../navigation/app_routes.dart';

/// 一行艺人名，每位艺人各自可点。
///
/// 跟官方网页播放器一样：多位艺人时每个名字是一个独立链接，中间用 ", " 隔开
/// （网页端在歌曲行里渲染成 `<a>周杰倫</a>,<a>梁心頤</a>`）。以前播放页整行只挂了一个
/// 点击，永远打开第一位艺人（#113）。
///
/// [enabled] 为 false 时只显示文字、不响应点击（比如外层整块另有点击行为）。
/// 鼠标悬停时只给当前这位艺人加下划线。
class ArtistLinks extends StatefulWidget {
  final List<SpotifyArtist> artists;
  final TextStyle? style;
  final bool enabled;

  /// 鼠标悬停时给艺人名加下划线（桌面播放栏用）。
  final bool hoverUnderline;

  /// 默认打开艺人页；测试或特殊场景可以替换。
  final void Function(BuildContext context, SpotifyArtist artist)? onOpen;

  static const separator = ', ';

  const ArtistLinks({
    super.key,
    required this.artists,
    this.style,
    this.enabled = true,
    this.hoverUnderline = false,
    this.onOpen,
  });

  @override
  State<ArtistLinks> createState() => _ArtistLinksState();
}

class _ArtistLinksState extends State<ArtistLinks> {
  final List<TapGestureRecognizer?> _recognizers = [];
  int? _hovered;

  @override
  void initState() {
    super.initState();
    _syncRecognizers();
  }

  @override
  void didUpdateWidget(ArtistLinks oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_sameArtists(oldWidget.artists, widget.artists) ||
        oldWidget.enabled != widget.enabled) {
      _hovered = null;
      _syncRecognizers();
    }
  }

  static bool _sameArtists(List<SpotifyArtist> a, List<SpotifyArtist> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id || a[i].name != b[i].name) return false;
    }
    return true;
  }

  bool _tappable(SpotifyArtist artist) =>
      widget.enabled && artist.id.isNotEmpty;

  void _syncRecognizers() {
    _disposeRecognizers();
    for (final artist in widget.artists) {
      _recognizers.add(
        _tappable(artist)
            ? (TapGestureRecognizer()..onTap = () => _open(artist))
            : null,
      );
    }
  }

  void _open(SpotifyArtist artist) {
    final open = widget.onOpen;
    if (open != null) {
      open(context, artist);
    } else {
      AppRoutes.openArtist(context, artist);
    }
  }

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r?.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _setHovered(int? index) {
    if (_hovered == index || !mounted) return;
    setState(() => _hovered = index);
  }

  @override
  Widget build(BuildContext context) {
    final artists = widget.artists;
    final spans = <InlineSpan>[];
    for (var i = 0; i < artists.length; i++) {
      if (i > 0) spans.add(const TextSpan(text: ArtistLinks.separator));
      final recognizer = i < _recognizers.length ? _recognizers[i] : null;
      final underline =
          widget.hoverUnderline && recognizer != null && _hovered == i;
      spans.add(
        TextSpan(
          text: artists[i].name,
          recognizer: recognizer,
          mouseCursor: recognizer != null
              ? SystemMouseCursors.click
              : MouseCursor.defer,
          onEnter: recognizer != null && widget.hoverUnderline
              ? (_) => _setHovered(i)
              : null,
          onExit: recognizer != null && widget.hoverUnderline
              ? (_) {
                  if (_hovered == i) _setHovered(null);
                }
              : null,
          style: underline
              ? const TextStyle(decoration: TextDecoration.underline)
              : null,
        ),
      );
    }
    return Text.rich(
      TextSpan(children: spans),
      style: widget.style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}
