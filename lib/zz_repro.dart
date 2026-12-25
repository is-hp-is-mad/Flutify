import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'models/playback_context.dart';
import 'models/appearance.dart';
import 'providers/appearance_provider.dart';
import 'providers/playback_provider.dart';
import 'providers/preferences_provider.dart';
import 'self_test/mock_services.dart';
import 'services/super_screen/super_screen_controls.dart';
import 'ui/app_automation.dart';
import 'ui/screens/main_shell.dart';
import 'ui/screens/player/full_player_sheet.dart';
import 'ui/screens/player/super_screen_page.dart';
import 'ui/shell/desktop/desktop_window.dart';

void zlog(String line) {
  final path = Platform.environment['ZZ_LOG'];
  if (path == null) return;
  File(path).writeAsStringSync(
    '${DateTime.now().toIso8601String()} $line\n',
    mode: FileMode.append,
    flush: true,
  );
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
      final appearance = shell.read<AppearanceProvider>();
      appearance.updateSettings(
        appearance.settings.copyWith(
          glassMaterial: Platform.environment['ZZ_GLASS'] == 'hyper'
              ? GlassMaterial.hyper
              : GlassMaterial.liquid,
        ),
      );
      if (Platform.environment['ZZ_PLAYER'] == '1') {
        unawaited(FullPlayerSheet.show(_shell()!));
        await _wait(1500);
      }
      void down(int x, int y, {bool right = false}) {
        _pos(x, y);
        _mouse(right ? 8 : 2, 0, 0, 0, 0);
      }

      void up({bool right = false}) => _mouse(right ? 16 : 4, 0, 0, 0, 0);
      final rounds = int.parse(Platform.environment['ZZ_ROUNDS'] ?? '15');
      for (var i = 0; i < rounds; i++) {
        unawaited(SuperScreenPage.open(_shell()!));
        await _wait(1300);
        if (!controls.showsElsewhere) {
          await controls.setDisplay('zz-right', on: true);
        }
        await _wait(2200);
        final way = i % 5;
        zlog('round $i way=$way page=${controls.pageOpen} shown=${controls.shown.length}');
        if (Platform.environment['ZZ_SHOT'] == '1' && i < 3) {
          await Process.run('powershell', [
            '-File',
            '${Directory.current.path}\\zz_shot.ps1',
            'r$i',
          ]);
        }
        if (way == 1) {
          down(750, 300);
          await _wait(60);
          up();
          await _wait(500);
        }
        switch (way) {
          case 0 || 1:
            _key(0x1B, 1, 0, 0);
            await _wait(50);
            _key(0x1B, 1, 2, 0);
          case 2 || 4:
            down(way == 2 ? 750 : 250, 300);
            await _wait(900);
            up();
          case 3:
            down(750, 300, right: true);
            await _wait(60);
            up(right: true);
        }
        await _wait(2200);
        zlog('round $i left page=${SuperScreenPage.isOpen} active=${controls.active}');
      }
      zlog('ALL DONE');
    } catch (e, st) {
      zlog('ERROR $e\n$st');
    }
    await DesktopWindow.quit();
  }
}
