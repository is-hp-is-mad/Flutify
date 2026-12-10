import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../models/artist.dart';
import '../../../services/spotify_api_service.dart';
import '../../navigation/app_routes.dart';
import '../toast/app_toast.dart';

/// 「转至艺人电台」：向 Spotify 取以该艺人为种子的电台歌单，然后打开歌单详情页。
///
/// 与网页版艺人页菜单相同：请求 spclient `inspiredby-mix/v2/seed_to_playlist/spotify:artist:…`，
/// 打开返回的第一张歌单。从这个页面播放时来源记为电台，顶栏显示「正在播放电台 · 艺人名」。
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
