import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../models/artist.dart';
import '../../../services/spotify_api_service.dart';
import '../../navigation/app_routes.dart';
import '../toast/app_toast.dart';

/// `转至艺人电台` (go to artist radio): fetches the radio playlist seeded by
/// this artist from Spotify, then opens the playlist detail page.
///
/// Same as the web app's artist page menu: requests spclient
/// `inspiredby-mix/v2/seed_to_playlist/spotify:artist:…` and opens the first
/// playlist returned. Playback from this page is attributed to radio, and the
/// top bar shows `正在播放电台 · 艺人名`.
class ArtistRadio {
  ArtistRadio._();

  static Future<void> open(BuildContext context, SpotifyArtist artist) async {
    final api = context.read<SpotifyApiService>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    final l10n = context.l10n;
    try {
      final radio = await api.getArtistRadio(artist);
      if (context.mounted) {
        AppRoutes.openPlaylist(context, radio, radioSeedName: artist.name);
      }
    } on SpotifyDataException catch (e) {
      final notFound = identical(e, SpotifyDataException.notFound);
      AppToast.showOn(
        messenger,
        notFound ? l10n.artistRadioUnavailable : l10n.artistRadioFailed,
        icon: Icons.sensors_off_rounded,
        tone: notFound ? ToastTone.warning : ToastTone.error,
      );
    }
  }
}
