import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'models/lyrics.dart';
import 'models/shortcut_settings.dart';
import 'models/super_screen_settings.dart';
import 'services/super_screen/super_screen_channel.dart';
import 'services/super_screen/super_screen_state.dart';
import 'ui/super_screen_mirror_app.dart';

void log(String line) {
  // ignore: avoid_print
  print('MULTI $line');
  final path = Platform.environment['MULTI_LOG'];
  if (path != null) {
    File(path).writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
  }
}

Future<void> main(List<String> args) async {
  if (args.contains(MethodChannelSuperScreen.mirrorArgument)) {
    runSuperScreenMirror();
    return;
  }
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.teal,
        body: Center(
          child: Text('MAIN WINDOW', style: TextStyle(fontSize: 60)),
        ),
      ),
    ),
  );
  final platform = MethodChannelSuperScreen();
  final state = SuperScreenState();
  [
    SuperScreenState.styleMessage(
      settings: const SuperScreenSettings(
        showPrevious: true,
        showProgress: true,
        showClock: true,
        background: SuperScreenBackground.color,
      ),
      shortcuts: const ShortcutSettings(),
      coverColor: 0xFF6A2A5E,
      accent: 0xFF7CE0A0,
      locale: 'zh',
      reduceMotion: false,
    ),
    SuperScreenState.trackMessage(
      const SuperScreenTrack(title: '安静的街', artist: '示例歌手', durationMs: 60000),
    ),
    SuperScreenState.lyricsMessage([
      for (var i = 0; i < 30; i++)
        LyricLine(startTimeMs: i * 2000, words: '第 $i 句歌词 line $i'),
    ]),
    SuperScreenState.playbackMessage(playing: true, positionMs: 0),
  ].forEach(state.apply);
  platform.events.listen((event) {
    switch (event) {
      case SuperScreenReady(:final id):
        log('ready $id');
        for (final message in state.snapshot()) {
          unawaited(platform.send(id, message));
        }
      case SuperScreenClosed(:final id):
        log('closed $id');
      case SuperScreenCommanded(:final command):
        log('command ${command.name}');
      case SuperScreenDisplaysChanged():
        log('displaysChanged');
    }
  });
  await Future<void>.delayed(const Duration(seconds: 3));
  final displays = await platform.displays();
  for (final d in displays) {
    log(
      'display ${d.id} "${d.name}" ${d.width}x${d.height} '
      'current=${d.current} rear=${d.rear}',
    );
  }
  final others = displays.where((d) => !d.current).toList();
  final target = (others.isEmpty ? displays : others).first.id;
  Future<void> open() async => log('open ${await platform.open(target)}');
  await open();
  log('phase shown');
  await Future<void>.delayed(const Duration(seconds: 25));
  await platform.close(target);
  log('phase closed');
  await Future<void>.delayed(const Duration(seconds: 3));
  // Quickly on, off and on again.
  await open();
  await platform.close(target);
  await open();
  log('phase reopened');
  await Future<void>.delayed(const Duration(seconds: 12));
  if (Platform.isAndroid) {
    await platform.close(target);
    log('phase done');
    return;
  }
  log('phase exit');
  if (Platform.isWindows || Platform.isMacOS) {
    await windowManager.ensureInitialized();
    await windowManager.destroy();
  } else {
    exit(0);
  }
}
