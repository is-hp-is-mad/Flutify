import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../core/utils/artwork_palette.dart';
import '../../providers/appearance_provider.dart';
import 'connect/now_playing_source.dart';

/// Dynamic color: extracts the dominant color when the current track's cover
/// changes and hands it to [AppearanceProvider] (only when "Follow cover color"
/// is on).
///
/// Lives outside MaterialApp and only subscribes to the cover URL and the
/// switch, so playback progress changes never trigger it.
class DynamicAccentSync extends StatefulWidget {
  final Widget child;

  const DynamicAccentSync({super.key, required this.child});

  @override
  State<DynamicAccentSync> createState() => _DynamicAccentSyncState();
}

class _DynamicAccentSyncState extends State<DynamicAccentSync> {
  String? _resolvedUrl;

  void _sync(String url, bool enabled) {
    if (!enabled || url == _resolvedUrl) return;
    _resolvedUrl = url;
    final appearance = context.read<AppearanceProvider>();
    if (url.isEmpty) {
      appearance.setArtworkColor(null);
      return;
    }
    final cached = ArtworkPalette.cached(url);
    if (cached != null) {
      appearance.setArtworkColor(cached);
      return;
    }
    ArtworkPalette.resolve(url).then((color) {
      // The track changed again while extracting: discard the stale result.
      if (mounted && _resolvedUrl == url) appearance.setArtworkColor(color);
    });
  }

  @override
  Widget build(BuildContext context) {
    // While controlling a remote device, follow the remote track's cover.
    final url = NowPlayingSource.track(context)?.coverUrl ?? '';
    final enabled = context.select<AppearanceProvider, bool>(
      (a) => a.settings.dynamicAccent,
    );
    if (!enabled) _resolvedUrl = null;
    // Other listeners can't be notified during build, so defer to the end of
    // the frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sync(url, enabled);
    });
    return widget.child;
  }
}
