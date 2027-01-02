// Temporary: walks the TV interface with the remote control and saves pictures.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/providers/appearance_provider.dart';
import 'package:flutify_app/ui/screens/auth/login_screen.dart';
import 'package:flutify_app/ui/tv/pages/tv_login_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import '../ui/tv/support/tv_app.dart';

class _Save extends GoldenFileComparator {
  @override
  Future<bool> compare(Uint8List bytes, Uri golden) async {
    File('/tmp/tour/${golden.path}').writeAsBytesSync(bytes);
    return true;
  }

  @override
  Future<void> update(Uri golden, Uint8List bytes) async {}
}

Future<void> _fonts(WidgetTester tester) async {
  Directory('/tmp/tour').createSync(recursive: true);
  goldenFileComparator = _Save();
  await tester.runAsync(() async {
    final list = json.decode(await rootBundle.loadString('FontManifest.json'));
    for (final f in list as List) {
      final loader = FontLoader(f['family'] as String);
      for (final a in f['fonts'] as List) {
        loader.addFont(rootBundle.load(a['asset'] as String));
      }
      await loader.load();
    }
    final file = File(
      '/usr/share/fonts/truetype/droid/DroidSansFallbackFull.ttf',
    );
    if (file.existsSync()) {
      final bytes = file.readAsBytesSync();
      final loader = FontLoader('Roboto')
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
    }
  });
}

const up = TvApp.up;
const down = TvApp.down;
const left = TvApp.left;
const right = TvApp.right;
const ok = TvApp.ok;

void main() {
  late TvApp app;
  var n = 0;
  var part = 'a';
  final errors = <String>[];

  Future<void> shot(WidgetTester tester, String name) async {
    for (
      Object? e = tester.takeException();
      e != null;
      e = tester.takeException()
    ) {
      errors.add('before $name: ${'$e'.split('\n').take(3).join(' | ')}');
    }
    n++;
    await expectLater(
      find.byType(MaterialApp).first,
      matchesGoldenFile('$part${n.toString().padLeft(2, '0')}$name.png'),
    );
    final focus = FocusManager.instance.primaryFocus;
    // ignore: avoid_print
    print('SHOT $part$n $name focus=${focus?.debugLabel}');
  }

  Future<void> end(WidgetTester tester) async {
    // ignore: avoid_print
    print('ERRORS ${errors.length}\n${errors.join('\n')}');
    await app.close();
    for (
      Object? e = tester.takeException();
      e != null;
      e = tester.takeException()
    ) {}
  }

  const limit = Timeout(Duration(minutes: 5));

  testWidgets('library', (tester) async {
    await _fonts(tester);
    part = 'a';
    app = await TvApp.start(tester);
    await app.key(left);
    await app.key(down, 2);
    await app.open();
    await app.key(up);
    await app.key(right, 4);
    await app.open();
    await shot(tester, 'sort');
    await app.back();
    await app.key(right);
    await app.open();
    await shot(tester, 'librarysearch');
    await app.back();
    await shot(tester, 'afterback');
    await app.key(right);
    await app.open();
    await shot(tester, 'newplaylist');
    await app.back();
    await app.key(down);
    await app.key(right, 2);
    await app.open();
    await shot(tester, 'ownplaylist');
    await app.key(down, 3);
    await app.open();
    await shot(tester, 'playlistmore');
    await app.open();
    await shot(tester, 'playlistsort');
    await app.back();
    await app.key(ok);
    await app.settle(10);
    await app.key(down, 2);
    await app.open();
    await shot(tester, 'select');
    await app.key(ok);
    await app.key(down);
    await app.key(ok);
    await shot(tester, 'selected');
    await app.back();
    await app.key(right);
    await app.key(down);
    await app.menu();
    await app.key(down, 4);
    await app.open();
    await shot(tester, 'artist');
    await app.key(down, 2);
    await shot(tester, 'artist-down');
    await app.back();
    await app.menu();
    await app.key(down, 5);
    await app.open();
    await shot(tester, 'album');
    await app.back();
    await app.menu();
    await app.key(down, 8);
    await shot(tester, 'songmenu-end');
    await app.open();
    await shot(tester, 'sleep');
    await end(tester);
  }, timeout: limit);

  testWidgets('settings', (tester) async {
    await _fonts(tester);
    part = 'b';
    app = await TvApp.start(tester);
    await app.key(left);
    await app.key(down, 3);
    await app.open();
    await app.open();
    await shot(tester, 'account');
    await app.open();
    await shot(tester, 'signout');
    await app.back();
    await app.key(down, 2);
    await app.open();
    await shot(tester, 'devicename');
    await app.back();
    await app.key(down);
    await app.open();
    for (var i = 0; i < 9; i++) {
      await app.key(down, 3);
      await shot(tester, 'lyrics$i');
    }
    await app.key(up, 3);
    await app.open();
    await shot(tester, 'ordermenu');
    await app.back();
    await app.back();
    await app.key(down);
    await app.open();
    await app.key(ok);
    await app.settle(10);
    await shot(tester, 'theme');
    await app.back();
    await app.key(down, 2);
    await app.key(right, 7);
    await app.open();
    await shot(tester, 'color');
    await app.back();
    await app.back();
    await app.key(down);
    await app.open();
    await app.key(ok);
    await app.settle(10);
    await shot(tester, 'proxy');
    await app.back();
    await app.key(down);
    await app.open();
    await shot(tester, 'proxymode');
    await app.key(down, 2);
    await app.open();
    await shot(tester, 'proxymanual');
    await end(tester);
  }, timeout: limit);

  testWidgets('login and low', (tester) async {
    await _fonts(tester);
    part = 'c';
    app = await TvApp.start(tester);
    final context = tester.element(find.byType(Scaffold).first);
    final appearance = context.read<AppearanceProvider>();
    appearance.update(
      appearance.settings.copyWith(tvLowPerformance: TvLowPerformance.on),
    );
    await app.settle();
    await shot(tester, 'low');
    await app.back();
    await shot(tester, 'toast');
    await app.key(right, 2);
    await app.open();
    await shot(tester, 'low-album');
    await app.key(right);
    await app.open();
    await shot(tester, 'low-player');
    await app.key(right, 3);
    await app.open();
    await shot(tester, 'low-lyrics');
    await app.back();
    await app.back();
    await app.back();
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => TvLoginView(
            onPhone: () {},
            onDesktopPair: () {},
            onDesktopBrowser: () {},
            onWeb: () {},
          ),
        ),
      ),
    );
    await app.settle();
    await shot(tester, 'login');
    await app.key(right);
    await shot(tester, 'login-desktop');
    await app.key(down);
    await shot(tester, 'login-desktop-browser');
    await app.back();
    unawaited(LoginScreen.open(context));
    await app.settle();
    await app.open();
    await shot(tester, 'login-phone');
    await end(tester);
  }, timeout: limit);
}
