import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../models/artist.dart';
import '../navigation/app_routes.dart';

/// A line of artist names, each artist individually tappable.
///
/// Like the official web player: with multiple artists each name is its own
/// link, separated by ", " (the web renders track rows as
/// `<a>周杰倫</a>,<a>梁心頤</a>`). Previously the player screen attached a single tap
/// to the whole line, which always opened the first artist (#113).
///
/// When [enabled] is false it only shows text and doesn't respond to taps (e.g.
/// when the enclosing block has its own tap behavior). On mouse hover only the
/// hovered artist is underlined.
class ArtistLinks extends StatefulWidget {
  final List<SpotifyArtist> artists;
  final TextStyle? style;
  final bool enabled;

  /// Underlines artist names on mouse hover (used by the desktop player bar).
  final bool hoverUnderline;

  /// Opens the artist page by default; tests or special cases can replace it.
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
