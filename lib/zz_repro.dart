import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'models/playback_context.dart';
import 'providers/playback_provider.dart';
import 'providers/preferences_provider.dart';
import 'self_test/mock_services.dart';
import 'services/super_screen/super_screen_channel.dart';
import 'services/super_screen/super_screen_controls.dart';
import 'services/super_screen/super_screen_state.dart';
import 'ui/app_automation.dart';
import 'ui/screens/main_shell.dart';
import 'ui/screens/player/super_screen_page.dart';

void zlog(String line) {
  final path = Platform.environment['ZZ_LOG'];
  if (path == null) return;
  File(path).writeAsStringSync(
    '${DateTime.now().toIso8601String()} $line\n',
    mode: FileMode.append,
    flush: true,
  );
}

/// The only display of the CI machine, listed twice: as the app's own and as
/// another one.
class ZzPlatform implements SuperScreenPlatform {
  final _real = MethodChannelSuperScreen();
  String _id = '';
  static const other = 'zz-other';

  @override
  Stream<SuperScreenEvent> get events => _real.events.map(
    (e) => switch (e) {
      SuperScreenReady() => const SuperScreenReady(other),
      SuperScreenClosed() => const SuperScreenClosed(other),
      _ => e,
    },
  );

  @override
  Future<List<SuperScreenDisplay>> displays() async {
    final list = await _real.displays();
    if (list.isEmpty) return list;
    final d = list.first;
    _id = d.id;
    return [
      SuperScreenDisplay(
        id: d.id,
        name: d.name,
        width: d.width,
        height: d.height,
        current: true,
      ),
      SuperScreenDisplay(
        id: other,
        name: 'other',
        width: d.width,
        height: d.height,
      ),
    ];
  }

  @override
  Future<bool> open(String id) => _real.open(_id);
  @override
  Future<void> close(String id) => _real.close(_id);
  @override
  Future<void> send(String id, SuperScreenMessage message) =>
      _real.send(_id, message);
}

typedef _KeyC = Void Function(Uint8, Uint8, Uint32, IntPtr);
typedef _KeyD = void Function(int, int, int, int);
typedef _PosC = Int32 Function(Int32, Int32);
typedef _PosD = int Function(int, int);
typedef _MouseC = Void Function(Uint32, Uint32, Uint32, Uint32, IntPtr);
typedef _MouseD = void Function(int, int, int, int, int);

final _user32 = DynamicLibrary.open('user32.dll');
final _key = _user32.lookupFunction<_KeyC, _KeyD>('keybd_event');
final _pos = _user32.lookupFunction<_PosC, _PosD>('SetCursorPos');
final _mouse = _user32.lookupFunction<_MouseC, _MouseD>('mouse_event');

class ZzRepro implements AppAutomation {
  final MockBootstrap bootstrap;
  final SuperScreenControls controls;
  ZzRepro(this.bootstrap, this.controls);

  @override
  Widget wrapContent(Widget child) => child;

  bool _started = false;
  @override
  void onAppStarted() {
    if (_started) return;
    _started = true;
    unawaited(_run());
  }

  Element? _shell() {
    Element? found;
    void walk(Element e) {
      if (found != null) return;
      if (e.widget is MainShell) {
        found = e;
        return;
      }
      e.visitChildren(walk);
    }

    walk(WidgetsBinding.instance.rootElement!);
    return found;
  }

  Future<void> _wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

  Future<void> _run() async {
    try {
      await _wait(6000);
      final shell = _shell()!;
      final prefs = shell.read<PreferencesProvider>();
      prefs.update(
        prefs.prefs.copyWith(
          superScreen: prefs.prefs.superScreen.copyWith(
            showGuide: false,
            showPrevious: true,
          ),
        ),
      );
      final tracks = bootstrap.catalog.coreTracks;
      final pl = bootstrap.catalog.playlists.first;
      await shell.read<PlaybackProvider>().playTrack(
        tracks.first,
        contextQueue: tracks,
        context: PlaybackContext.playlist(pl.name, uri: pl.contextUri),
      );
      await _wait(2500);
      final rounds = int.parse(Platform.environment['ZZ_ROUNDS'] ?? '12');
      for (var i = 0; i < rounds; i++) {
        final onMirror = i.isOdd;
        unawaited(SuperScreenPage.open(_shell()!));
        await _wait(2000);
        zlog('round $i page=${SuperScreenPage.isOpen} mirrorFocus=$onMirror');
        if (!controls.showsElsewhere) {
          await controls.setDisplay(ZzPlatform.other, on: true);
        }
        await _wait(3500);
        zlog('round $i mirror=${controls.showsElsewhere} '
            'lines=${controls.state.lines.length} playing=${controls.state.playing}');
        if (onMirror) {
          _pos(500, 300);
          _mouse(2, 0, 0, 0, 0);
          await _wait(60);
          _mouse(4, 0, 0, 0, 0);
          await _wait(700);
        }
        if (Platform.environment['ZZ_SHOT'] == '1') {
          await Process.run('powershell', ['-File', '${Directory.current.path}\\zz_shot.ps1', 'r$i']);
        }
        zlog('round $i esc');
        _key(0x1B, 1, 0, 0);
        await _wait(50);
        _key(0x1B, 1, 2, 0);
        await _wait(3000);
        zlog('round $i after esc page=${SuperScreenPage.isOpen} '
            'active=${controls.active}');
      }
      zlog('ALL DONE');
    } catch (e, st) {
      zlog('ERROR $e\n$st');
    }
    exit(0);
  }
}
