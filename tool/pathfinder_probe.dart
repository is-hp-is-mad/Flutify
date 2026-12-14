// Dev tool: probes Pathfinder / spclient endpoints with the desktop session
// saved by the app, recording whether the inputs are accepted and the
// response structure.
//
// Purpose: confirm inputs and response structure when reverse-engineering a
// new persisted query (needs a signed-in desktop session on this machine).
// Usage (in the app directory): dart run tool/pathfinder_probe.dart
//   [operation name ...]
// Full responses go to tool/probe_out/<operation name>.json (gitignored,
// contain account data); the terminal shows only status codes and field
// structure, never any token.
import 'dart:convert';
import 'dart:io';

// All feature requests use the web player identity (see
// lib/services/auth/client_profile.dart)
const _ua =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/154.0.0.0 Safari/537.36';
const _appVersion = '1.3.8.509.g26b6eac7300d';

// Sample entities for probing
const _album = 'spotify:album:4yP0hdKOZPNshxUOjY0cZj'; // After Hours
const _artist = 'spotify:artist:1Xyo4u8uXC1ZmMpatF05PJ'; // The Weeknd
const _playlistId = '37i9dQZF1DXcBWIGoYBM5M'; // Today's Top Hits
const _track = 'spotify:track:0VjIjW4GlUZAMYd2vXMi3b'; // Blinding Lights
const _show = 'spotify:show:4rOoJ6Egrf8K2IrywzwOMk'; // The Joe Rogan Experience
const _episode =
    'spotify:episode:4ar2L3XOkq9IT8ezkHd8vP'; // from the searchEpisodes probe results

final Map<String, _Op> _ops = {
  'home':
      _Op('76243c78b0e20ecdbe41b794dec8cbe73f75e585b0a7201b8d2e84578412847a', {
        'homeEndUserIntegration': 'INTEGRATION_DESKTOP',
        'timeZone': 'Asia/Shanghai',
        'sp_t': '',
        'facet': '',
        'sectionItemsLimit': 10,
        'includeEpisodeContentRatingsV2': false,
      }),
  'browseAll': _Op(
    'dbd8b55e09a58afc52eab438bc228ba28fd72ac2f2148c6c26354980e4579001',
    {
      'pagePagination': {'offset': 0, 'limit': 10},
      'sectionPagination': {'offset': 0, 'limit': 99},
      'browseEndUserIntegration': 'INTEGRATION_DESKTOP',
    },
  ),
  'getAlbum': _Op(
    '6a74b456cd1735c9193d9e8ec8cc5184cad7ce13572210315229db3975964361',
    {'uri': _album, 'locale': '', 'offset': 0, 'limit': 50},
  ),
  'queryArtistOverview': _Op(
    '7bdc7185c219898c7a2b659cfff2f8ce066dd2d9a97f8b7c4bde92ccfec28310',
    {'uri': _artist, 'locale': '', 'preReleaseV2': false},
  ),
  'queryArtistDiscographyAll': _Op(
    '5e07d323febb57b4a56a42abbf781490e58764aa45feb6e3dc0591564fc56599',
    {'uri': _artist, 'offset': 0, 'limit': 20, 'order': 'DATE_DESC'},
  ),
  'searchDesktop':
      _Op('db61238974d27839a136c9dc02bfdbe3fab7635f21cf85976ebff9a1ee281345', {
        'searchTerm': 'weeknd',
        'offset': 0,
        'limit': 10,
        'numberOfTopResults': 5,
        'includeAudiobooks': false,
        'includeArtistHasConcertsField': false,
        'includePreReleases': false,
        'includeLocalConcertsField': false,
        'includeAuthors': false,
      }),
  // Right pane `正在播放` (NPV): artist card / providers / tours
  'queryNpvArtist':
      _Op('604b3771fc8c748bd344d8db8eb1bf2d9cb4f381556cdc0879ddb17a97c80546', {
        'artistUri': _artist,
        'trackUri': _track,
        'contributorsLimit': 10,
        'contributorsOffset': 0,
        'enableRelatedVideos': true,
        'enableRelatedAudioTracks': true,
      }),
  'npvV2TrackSupplementalSections': _Op(
    '3268e307f08330b620de5c161a03b48acf66ec57164eac446e0653694a485764',
    {'trackUri': _track},
  ),
  'queryTrackCreditsGroupedModal': _Op(
    'f135fb9be58a72d041ab5d214d817021a272405d883860468e2627afb01a3ca9',
    {'trackUri': _track, 'contributorsLimit': 50, 'contributorsOffset': 0},
  ),
  'ArtistConcerts': _Op(
    'ef53c43b865496b9890b7167eab1dc614a8949ef9451b3c41184ea888de8bd2b',
    {'artistId': _artist},
  ),
  // ---- Podcasts ----
  'searchPodcasts':
      _Op('0195d9f61b43606d490bca64c3456e3593528cea6cc05c7e822c7c42beed0f4e', {
        'searchTerm': 'podcast',
        'offset': 0,
        'limit': 5,
        'numberOfTopResults': 5,
        'includeAudiobooks': false,
        'includeArtistHasConcertsField': false,
        'includePreReleases': false,
        'includeLocalConcertsField': false,
        'includeAuthors': false,
      }),
  'searchEpisodes':
      _Op('c9ee277c533bd3f191f9f09bee04f8e4e81bdc48f4d2fadbf67e504c75dc3fe1', {
        'searchTerm': 'podcast',
        'offset': 0,
        'limit': 5,
        'numberOfTopResults': 5,
        'includeAudiobooks': false,
        'includeArtistHasConcertsField': false,
        'includePreReleases': false,
        'includeLocalConcertsField': false,
        'includeAuthors': false,
      }),
  // Show name (also checks the input format for podcast entity queries)
  'getPodcastOrBookName': _Op(
    '631676b4cf1eb7c93d1133e3f1f17e5bfe8d6a5e2fb9560148bac61f1531f267',
    {'uri': _show},
  ),
  // Child entity list (guess: the show's episode list)
  'lookupChildEntities': _Op(
    '91ce02e32b19123de231dc8de91fe4b9ab84eca087d4c015549308d77fbb6d10',
    {
      'uris': [_show],
    },
  ),
  // Episode metadata (same document as decorateContextTracks, fed an episode
  // URI)
  'decorateContextEpisodesOrChapters': _Op(
    '383de00240775c39a6afe0b1055dc562b2a3930894201f9762f3fc32a74971c7',
    {
      'uris': [_episode],
    },
  ),
  // Episode playback state (guess: the input is the show uri + paging)
  'showItemsPlayedState': _Op(
    '4a070b9bfab2e8537a5271e6839bc3ef51501dcac8170b5fb69a98f967c5fb60',
    {'uri': _show, 'offset': 0, 'limit': 10},
  ),
  // NPV episode info
  'queryNpvEpisode': _Op(
    'b1cb5ba81403b81628bd4b73e4b15cabde1898a2ed63667b30bfd053f82a281f',
    {'uri': _episode},
  ),
  // Playlists offered by `添加到歌单` (ones the current account can edit); the
  // hash is taken from open.spotify.com web-player.632a438d.js
  'editablePlaylists': _Op(
    'd5c4b8096437dcc2ac9528c91dfcd299e35b747cda2f8f75d28f41f49c5092ba',
    {
      'offset': 0,
      'limit': 50,
      'textFilter': '',
      'folderUri': null,
      'uris': [_track],
    },
  ),
  // Podcast entity artwork and extracted colors
  'fetchExtractedColorAndImageForPodcastEntity': _Op(
    'b2d6d99fb6237952dfa6638385f9c6085f1b1fb9d0468753ca6ad98ff45adc6f',
    {'uri': _show},
  ),
};

Future<void> main(List<String> args) async {
  // Current settings live in %APPDATA%\Flutify\Flutify; older versions used
  // com.flutify.music\flutify_app
  final appData = Platform.environment['APPDATA'];
  final prefsFile = [
    File('$appData\\Flutify\\Flutify\\shared_preferences.json'),
    File('$appData\\com.flutify.music\\flutify_app\\shared_preferences.json'),
  ].firstWhere((f) => f.existsSync());
  final prefs =
      jsonDecode(prefsFile.readAsStringSync()) as Map<String, dynamic>;
  final token = prefs['flutter.sp_access_token'] as String;
  final clientToken = prefs['flutter.sp_client_token'] as String? ?? '';
  final expiry = prefs['flutter.sp_access_token_expiry'] as int? ?? 0;
  if (expiry < DateTime.now().millisecondsSinceEpoch) {
    stdout.writeln('access_token 已过期，请先打开 App 让它续期');
    exit(1);
  }

  final headers = {
    'authorization': 'Bearer $token',
    'client-token': clientToken,
    'user-agent': _ua,
    'app-platform': 'WebPlayer',
    'spotify-app-version': _appVersion,
    'origin': 'https://open.spotify.com',
    'referer': 'https://open.spotify.com/',
    'accept': 'application/json',
    'accept-language': Platform.environment['PROBE_LANG'] ?? 'zh-CN',
  };
  final out = Directory('tool/probe_out')..createSync(recursive: true);
  final client = HttpClient();

  // Batch-fill track info using the track URIs from the playlist probe results
  final playlistDump = File('${out.path}/playlist.json');
  if (playlistDump.existsSync()) {
    final items =
        (jsonDecode(playlistDump.readAsStringSync())['contents']['items']
                as List)
            .take(3);
    _ops['decorateContextTracks'] = _Op(
      '383de00240775c39a6afe0b1055dc562b2a3930894201f9762f3fc32a74971c7',
      {
        'uris': [for (final i in items) i['uri']],
      },
    );
  }

  final names = args.isEmpty ? [..._ops.keys, 'playlist'] : args;
  for (final name in names) {
    // playlist:<id>: fetch any playlist (e.g. dynamic playlists such as daylist)
    if (name.startsWith('playlist:')) {
      final id = name.substring(9);
      await _get(
        client,
        'playlist_$id',
        Uri.parse(
          'https://spclient.wg.spotify.com/playlist/v2/playlist/$id?decorate=attributes,length,owner&from=0&length=100',
        ),
        headers,
        out,
      );
      continue;
    }
    // Song radio: seed track → radio playlist
    if (name == 'radio') {
      await _get(
        client,
        'radio',
        Uri.parse(
          'https://spclient.wg.spotify.com/inspiredby-mix/v2/seed_to_playlist/$_track?response-format=json',
        ),
        headers,
        out,
      );
      continue;
    }
    // Mobile show details (the spclient REST path matching cosmos sp://; checks
    // whether HTTPS works)
    if (name == 'coreshow') {
      await _get(
        client,
        'coreshow',
        Uri.parse(
          'https://spclient.wg.spotify.com/core-show/v1/shows/4zmKf7s1X6WY1rF2GdyHSy?market=from_token',
        ),
        headers,
        out,
      );
      continue;
    }
    // Credits (REST version)
    if (name == 'credits_rest') {
      await _get(
        client,
        'credits_rest',
        Uri.parse(
          'https://spclient.wg.spotify.com/track-credits-view/v0/experimental/${_track.split(':').last}/credits',
        ),
        headers,
        out,
      );
      continue;
    }
    if (name == 'playlist') {
      await _get(
        client,
        'playlist',
        Uri.parse(
          'https://spclient.wg.spotify.com/playlist/v2/playlist/$_playlistId?decorate=attributes,length,owner',
        ),
        headers,
        out,
      );
      continue;
    }
    final op = _ops[name];
    if (op == null) continue;
    // Try v2 first (POST JSON), then fall back to v1 (GET query parameters)
    final body = jsonEncode({
      'variables': op.variables,
      'operationName': name,
      'extensions': {
        'persistedQuery': {'version': 1, 'sha256Hash': op.hash},
      },
    });
    final ok = await _post(
      client,
      '$name.v2',
      Uri.parse('https://api-partner.spotify.com/pathfinder/v2/query'),
      body,
      headers,
      out,
    );
    if (!ok) {
      await _get(
        client,
        '$name.v1',
        Uri.parse(
          'https://api-partner.spotify.com/pathfinder/v1/query',
        ).replace(
          queryParameters: {
            'operationName': name,
            'variables': jsonEncode(op.variables),
            'extensions': jsonEncode({
              'persistedQuery': {'version': 1, 'sha256Hash': op.hash},
            }),
          },
        ),
        headers,
        out,
      );
    }
  }
  client.close();
}

Future<bool> _post(
  HttpClient c,
  String label,
  Uri uri,
  String body,
  Map<String, String> h,
  Directory out,
) async {
  final req = await c.postUrl(uri);
  h.forEach(req.headers.set);
  req.headers.contentType = ContentType.json;
  req.write(body);
  return _report(label, await req.close(), out);
}

Future<bool> _get(
  HttpClient c,
  String label,
  Uri uri,
  Map<String, String> h,
  Directory out,
) async {
  final req = await c.getUrl(uri);
  h.forEach(req.headers.set);
  return _report(label, await req.close(), out);
}

Future<bool> _report(
  String label,
  HttpClientResponse res,
  Directory out,
) async {
  final text = await res.transform(utf8.decoder).join();
  File('${out.path}/$label.json').writeAsStringSync(text);
  dynamic json;
  try {
    json = jsonDecode(text);
  } catch (_) {}
  final hasErrors = json is Map && json['errors'] != null;
  stdout.writeln(
    '[$label] HTTP ${res.statusCode}${hasErrors ? '  errors: ${_short(jsonEncode(json['errors']))}' : ''}',
  );
  if (json != null) stdout.writeln(_shape(json, 0, 4));
  return res.statusCode == 200 && !hasErrors;
}

String _short(String s) => s.length > 300 ? '${s.substring(0, 300)}…' : s;

/// Prints the JSON structure (key names and types), expanding only the first
/// element of arrays.
String _shape(dynamic v, int depth, int maxDepth) {
  final pad = '  ' * (depth + 1);
  if (v is Map) {
    if (depth >= maxDepth) return '{…${v.length} keys}';
    return v.entries
        .map((e) => '\n$pad${e.key}: ${_shape(e.value, depth + 1, maxDepth)}')
        .join();
  }
  if (v is List) {
    if (v.isEmpty) return '[]';
    return '[${v.length}] ${_shape(v.first, depth + 1, maxDepth)}';
  }
  if (v is String) {
    return 'str(${v.length > 40 ? '${v.substring(0, 40)}…' : v})';
  }
  return v.runtimeType.toString();
}

class _Op {
  final String hash;
  final Map<String, Object?> variables;
  const _Op(this.hash, this.variables);
}
