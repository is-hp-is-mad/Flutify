// Temporary: shows the discovery feed with local clips and lets a script press
// buttons over HTTP (port 8899) while it reads the system media card.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutify_app/l10n/app_locale.dart';
import 'package:flutify_app/models/app_preferences.dart';
import 'package:flutify_app/models/watch_feed.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/models/artist.dart';
import 'package:flutify_app/models/album.dart';
import 'package:flutify_app/models/image.dart';
import 'package:flutify_app/providers/library_provider.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/services/media_controls/media_controls_sync.dart';
import 'package:flutify_app/services/media_controls/mpris_media_controls.dart';
import 'package:flutify_app/services/media_controls/multi_media_controls.dart';
import 'package:flutify_app/services/media_controls/system_media_controls.dart';
import 'package:flutify_app/services/spotify_api_service.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/services/taskbar_lyrics/taskbar_lyrics_channel.dart';
import 'package:flutify_app/services/taskbar_lyrics/taskbar_lyrics_controls.dart';
import 'package:flutify_app/services/watchfeed/preview_player.dart';
import 'package:flutify_app/services/watchfeed/watch_feed_decoder.dart';
import 'package:flutify_app/services/widget/widget_bridge.dart';
import 'package:flutify_app/ui/screens/watchfeed/desktop/desktop_watch_feed.dart';
import 'package:flutify_app/ui/screens/watchfeed/watch_feed_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import '../../test/fakes/fake_audio_player_service.dart';
import '../../test/fakes/fake_track_audio_source.dart';

const base = 'http://127.0.0.1:8899';
const seconds = 14;
final navigator = GlobalKey<NavigatorState>();
final desktop = Platform.isWindows || Platform.isLinux || Platform.isMacOS;

Uint8List wav(int hz) {
  const rate = 16000;
  final n = rate * seconds;
  final data = ByteData(44 + n * 2);
  void text(int at, String s) {
    for (var i = 0; i < s.length; i++) {
      data.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  data.setUint32(4, 36 + n * 2, Endian.little);
  text(8, 'WAVEfmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, rate, Endian.little);
  data.setUint32(28, rate * 2, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  text(36, 'data');
  data.setUint32(40, n * 2, Endian.little);
  for (var i = 0; i < n; i++) {
    data.setInt16(
      44 + i * 2,
      (3000 * sin(2 * pi * hz * i / rate)).round(),
      Endian.little,
    );
  }
  return data.buffer.asUint8List();
}

Future<Uint8List> cover(int i) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final colors = [Colors.grey, Colors.red, Colors.green, Colors.blue];
  canvas.drawColor(colors[i % 4], BlendMode.src);
  canvas.drawCircle(
    const Offset(150, 150),
    40.0 + i * 20,
    Paint()..color = Colors.white,
  );
  final image = await recorder.endRecording().toImage(300, 300);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

WatchFeedItem item(int i) => WatchFeedItem(
  id: 'item$i',
  uri: 'spotify:track:clip$i',
  visual: WatchFeedVisual(
    kind: WatchFeedVisualKind.trackPreview,
    imageUrl: '$base/cover$i.png',
  ),
  audio: WatchFeedAudio(url: '$base/clip$i.wav'),
  entityRow: WatchFeedEntityRow(
    title: 'Clip $i',
    playUri: 'spotify:track:clip$i',
    imageUrl: '$base/cover$i.png',
  ),
  track: SpotifyTrack(
    id: 'clip$i',
    name: 'Clip $i',
    uri: 'spotify:track:clip$i',
    artists: [
      SpotifyArtist(id: 'a$i', name: 'Feed Artist', uri: 'spotify:artist:a'),
    ],
  ),
);

class Decoder implements WatchFeedDecoder {
  @override
  Future<WatchFeedPage> feed(Uint8List bytes) async =>
      WatchFeedPage(items: [item(1), item(2), item(3)]);
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows || Platform.isLinux) {
    JustAudioMediaKit.ensureInitialized();
  }
  final clips = {for (var i = 1; i <= 3; i++) i: wav(220 * i)};
  final covers = {for (var i = 0; i <= 3; i++) i: await cover(i)};
  final storage = await StorageService.init();
  await storage.auth.setAccessToken('token');
  final engine = FakeAudioPlayerService();
  final playback = PlaybackProvider(
    engine,
    storage.playback,
    audioLoader: FakeTrackAudioSource(),
  );
  // The stand-in engine reports back like a real one
  var was = false;
  var position = const Duration(seconds: 70);
  Timer.periodic(const Duration(milliseconds: 200), (_) {
    if (engine.isPlaying != was) {
      was = engine.isPlaying;
      engine.stateController.add(PlayerState(was, ProcessingState.ready));
    }
    if (was) {
      position += const Duration(milliseconds: 200);
      engine.positionController.add(position);
    }
  });
  final tmp = await Directory.systemTemp.createTemp('feed');
  Future<String> file(String url) async {
    final f = File('${tmp.path}/${url.hashCode}.png');
    if (!f.existsSync()) await f.writeAsBytes(await http.readBytes(Uri.parse(url)));
    return f.path;
  }

  final system = await SystemMediaControls.create(artworkFile: file);
  final taskbar = Platform.isWindows
      ? TaskbarLyricsControls(MethodChannelTaskbarLyrics())
      : null;
  taskbar?.configure(
    enabled: true,
    style: const TaskbarLyricsStyle(mode: TaskbarLyricsColor.white),
  );
  final mpris = Platform.isLinux ? MprisMediaControls(artworkFile: file) : null;
  await mpris?.setEnabled(true);
  MediaControlsSync(
    playback,
    MultiMediaControls([?system, ?taskbar, ?mpris]),
    widget: Platform.isAndroid || Platform.isIOS
        ? WidgetBridge(artworkFile: file)
        : null,
  );
  final api = SpotifyApiService(
    storage.auth,
    MockClient((_) async => http.Response.bytes([0], 200)),
    Decoder(),
  );
  final player = WatchFeedPreviewPlayer();

  final song = SpotifyTrack(
    id: 'main1',
    name: 'Main Song',
    uri: 'spotify:track:main1',
    durationMs: 200000,
    artists: const [
      SpotifyArtist(id: 'm', name: 'Main Artist', uri: 'spotify:artist:m'),
    ],
    album: const SpotifyAlbum(
      id: 'al',
      name: 'Main Album',
      images: [SpotifyImage(url: '$base/cover0.png')],
    ),
  );

  Future<String> command(String name, Map<String, String> q) async {
    switch (name) {
      case '/main':
        await playback.playTrack(song, contextQueue: [song]);
        engine.durationController.add(const Duration(seconds: 200));
        engine.stateController.add(PlayerState(true, ProcessingState.ready));
        engine.positionController.add(position);
      case '/open':
        final context = navigator.currentContext!;
        if (desktop) {
          unawaited(
            navigator.currentState!.push(
              PageRouteBuilder<void>(
                opaque: false,
                pageBuilder: (_, _, _) => DesktopWatchFeed(
                  feedUri: 'spotify:watch-feed:artist:a',
                  title: 'Feed',
                  opener: context,
                  player: player,
                  initialPage: WatchFeedEntityPage(
                    items: [item(1), item(2), item(3)],
                    totalCount: 3,
                  ),
                ),
              ),
            ),
          );
        } else {
          unawaited(
            navigator.currentState!.push(
              MaterialPageRoute<void>(
                builder: (_) => WatchFeedScreen(
                  feedUri: 'spotify:watch-feed:discovery-feed:x',
                  title: '#feed',
                  player: player,
                ),
              ),
            ),
          );
        }
      case '/cycle':
        final busy = int.parse(q['busy'] ?? '0');
        final p = WatchFeedPreviewPlayer()..setBaseVolume(0.1);
        final took = <String>[];
        for (var i = 0; i < 15; i++) {
          final watch = Stopwatch()..start();
          final load = p.play(item(i % 3 + 1).audio!);
          if (busy > 0) {
            for (var k = 0; k < 6; k++) {
              await Future<void>.delayed(Duration.zero);
              final spin = Stopwatch()..start();
              while (spin.elapsedMilliseconds < busy) {}
            }
          }
          final ok = await load
              .then((_) => true)
              .timeout(const Duration(seconds: 3), onTimeout: () => false);
          took.add(ok ? '${watch.elapsedMilliseconds}' : 'STUCK');
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
        p.dispose();
        return 'cycle busy=$busy: ${took.join(' ')}';
      case '/close':
        navigator.currentState!.pop();
      case '/press' || '/seek':
        // Same as the native side calling in
        final call = name == '/press'
            ? MethodCall('button', q['b'])
            : MethodCall('seek', int.parse(q['ms']!));
        ServicesBinding.instance.channelBuffers.push(
          'flutify/media_controls',
          const StandardMethodCodec().encodeMethodCall(call),
          (_) {},
        );
      case '/minimize':
        await windowManager.minimize();
      case '/restore':
        await windowManager.restore();
    }
    return '';
  }

  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 8899);
  server.listen((request) async {
    final path = request.uri.path;
    final response = request.response;
    final number = int.tryParse(path.replaceAll(RegExp('[^0-9]'), ''));
    if (path.startsWith('/clip') || path.startsWith('/cover')) {
      final isClip = path.startsWith('/clip');
      final body = (isClip ? clips : covers)[number]!;
      response.headers
        ..contentType = isClip
            ? ContentType('audio', 'wav')
            : ContentType('image', 'png')
        ..set('Accept-Ranges', 'bytes');
      final range = RegExp(
        r'bytes=(\d+)-(\d*)',
      ).firstMatch(request.headers.value('range') ?? '');
      var from = 0, to = body.length;
      if (range != null) {
        from = int.parse(range[1]!);
        if (range[2]!.isNotEmpty) to = min(to, int.parse(range[2]!) + 1);
        response
          ..statusCode = 206
          ..headers.set('Content-Range', 'bytes $from-${to - 1}/${body.length}');
      }
      response.contentLength = to - from;
      if (request.method != 'HEAD') {
        response.add(Uint8List.sublistView(body, from, to));
      }
      await response.close();
      return;
    }
    String result;
    try {
      result = await command(path, request.uri.queryParameters);
      if (result.isEmpty) {
        result = jsonEncode({
          'mainPlaying': playback.isPlaybackActive,
          'mainSeeks': '${engine.seeks}',
          'clip': player.currentUrl?.split('/').last,
          'clipPlaying': player.isPlaying,
          'clipMuted': player.muted,
          'clipAt': player.position.value.inMilliseconds,
          'clipLength': player.duration.inMilliseconds,
          'life': '${WidgetsBinding.instance.lifecycleState?.name}',
        });
      }
    } catch (e, s) {
      result = 'ERROR $e\n$s';
    }
    response.write('$result\n');
    await response.close();
  });
  if (desktop) {
    await windowManager.ensureInitialized();
    await windowManager.setSize(const Size(1200, 760));
    await windowManager.show();
  }
  runApp(
    MultiProvider(
      providers: [
        Provider<SpotifyApiService>.value(value: api),
        ChangeNotifierProvider<PlaybackProvider>.value(value: playback),
        ChangeNotifierProvider(create: (_) => LibraryProvider(storage.library)),
        ChangeNotifierProvider(
          create: (_) => PreferencesProvider(storage.preferences),
        ),
        Provider<TaskbarLyricsControls?>.value(value: taskbar),
      ],
      child: MaterialApp(
        navigatorKey: navigator,
        locale: const Locale('zh'),
        supportedLocales: AppLocale.supportedLocales,
        localizationsDelegates: AppLocale.delegates,
        home: const Scaffold(body: Center(child: Text('probe'))),
      ),
    ),
  );
}
