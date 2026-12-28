// TEMPORARY: drives the app in mock mode in the iPhone simulator and asks the
// host for a screenshot at each stop. Removed before merging. (2)
// ignore_for_file: use_build_context_synchronously, avoid_print
import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:provider/provider.dart';

import 'bootstrap/app_bootstrap.dart';
import 'core/render/frame_rate_binding.dart';
import 'l10n/l10n.dart';
import 'models/appearance.dart';
import 'models/playback_context.dart';
import 'providers/appearance_provider.dart';
import 'providers/playback_provider.dart';
import 'providers/spotify_provider.dart';
import 'self_test/launch_args.dart';
import 'self_test/mock_services.dart';
import 'ui/navigation/app_routes.dart';
import 'ui/screens/home/home_screen.dart';
import 'ui/screens/player/queue_sheet.dart';
import 'ui/screens/search/category_screen.dart';
import 'ui/screens/settings/settings_category.dart';
import 'ui/screens/settings/settings_screen.dart';
import 'ui/shell/mobile/mobile_bottom_bar.dart';
import 'ui/widgets/app_startup.dart';
import 'ui/widgets/native_glass.dart';
import 'ui/widgets/toast/app_toast.dart';

Future<void> main() async {
  FrameRateBinding.ensureInitialized();
  FlutterError.onError = (d) => unawaited(_log('ERROR ${d.exception}'));
  runApp(
    AppStartup(
      initialize: (stage) =>
          initializeFlutifyApp(stage, const LaunchArgs(mockMode: true)),
    ),
  );
  unawaited(
    _tour().catchError((Object e, StackTrace s) => _log('FATAL $e\n$s')),
  );
}

Future<void> _get(String path) async {
  final client = HttpClient();
  try {
    final r = await client.getUrl(Uri.parse('http://127.0.0.1:8123$path'));
    await (await r.close()).drain<void>();
  } finally {
    client.close();
  }
}

Future<void> _log(String m) => _get('/log?m=${Uri.encodeQueryComponent(m)}');

String _prefix = '';
Future<void> _shot(String name, {int settle = 1200}) async {
  await Future<void>.delayed(Duration(milliseconds: settle));
  await _get('/shot?name=$_prefix$name');
}

Future<void> _wait([int ms = 900]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

Element? _find(bool Function(Element) test, {bool last = false}) {
  Element? hit;
  void walk(Element e) {
    if (hit != null && !last) return;
    final w = e.widget;
    if (w is Offstage && w.offstage) return;
    if (test(e)) hit = e;
    e.visitChildren(walk);
  }

  walk(WidgetsBinding.instance.rootElement!);
  return hit;
}

Element? _type<T>() => _find((e) => e.widget is T, last: true);

Future<void> _tap(Element? e) async {
  if (e == null) return _log('nothing to tap');
  final box = e.renderObject! as RenderBox;
  final at = box.localToGlobal(box.size.center(Offset.zero));
  final b = GestureBinding.instance;
  b.handlePointerEvent(PointerDownEvent(position: at, pointer: 77));
  await _wait(40);
  b.handlePointerEvent(PointerUpEvent(position: at, pointer: 77));
}

BuildContext get _home => _type<HomeScreen>()!;
NavigatorState get _root => Navigator.of(_home, rootNavigator: true);

Future<void> _step(String name, Future<void> Function() body) async {
  try {
    await body();
  } catch (e) {
    await _log('$_prefix$name failed: $e');
  }
  timeDilation = 1;
  _root.popUntil((r) => r.isFirst);
  await _wait(500);
}

Future<void> _pop() async {
  final nav = AppRoutes.contentNavigator?.call();
  if (nav != null && nav.canPop()) nav.pop();
  await _wait(700);
}

Future<void> _tour() async {
  while (WidgetsBinding.instance.rootElement == null ||
      _type<HomeScreen>() == null) {
    await _wait(300);
  }
  await _wait(4000);
  final mock = await MockBootstrap.create();
  final catalog = mock.catalog;
  final appearance = _home.read<AppearanceProvider>();
  final playback = _home.read<PlaybackProvider>();
  final list = catalog.playlists.first;
  await playback.playTrack(
    catalog.coreTracks.first,
    contextQueue: catalog.coreTracks,
    context: PlaybackContext.playlist(list.name, uri: list.contextUri),
  );
  final original = appearance.settings;
  final l10n = _home.l10n;

  for (final (name, mode, material) in [
    ('L-', ThemeMode.light, GlassMaterial.native),
    ('D-', ThemeMode.dark, GlassMaterial.native),
  ]) {
    _prefix = name;
    appearance.update(
      original.copyWith(themeMode: mode, glassMaterial: material),
    );
    await _wait(1500);
    await _shot('00-home');

    await _step('06-fade', () async {
      unawaited(
        showDialog<void>(
          context: _home,
          barrierColor: Colors.transparent,
          builder: (_) => Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final o in [0.2, 0.5, 0.9, 1.0])
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Opacity(
                    opacity: o,
                    child: NativeGlass(
                      borderRadius: BorderRadius.circular(24),
                      child: SizedBox(
                        width: 320,
                        height: 90,
                        child: Center(child: Text('$o')),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
      await _shot('06-fade');
    });

    await _step('01-playlist', () async {
      AppRoutes.openPlaylist(_home, list);
      await _shot('01-playlist', settle: 2500);
      final s = _find(
        (e) =>
            e is StatefulElement &&
            e.state is ScrollableState &&
            (e.state as ScrollableState).position.maxScrollExtent > 700 &&
            (e.state as ScrollableState).position.axis == Axis.vertical,
        last: true,
      );
      ((s! as StatefulElement).state as ScrollableState).position.jumpTo(700);
      await _shot('01-playlist-scrolled');
    });
    await _pop();

    await _step('02-artist', () async {
      AppRoutes.openArtist(_home, catalog.artists.first);
      await _shot('02-artist', settle: 2500);
      AppRoutes.openArtistAlbums(_home, catalog.artists.first);
      await _shot('02-artist-catalog', settle: 2000);
      await _pop();
      final s = _find(
        (e) =>
            e is StatefulElement &&
            e.state is ScrollableState &&
            (e.state as ScrollableState).position.maxScrollExtent > 700 &&
            (e.state as ScrollableState).position.axis == Axis.vertical,
        last: true,
      );
      ((s! as StatefulElement).state as ScrollableState).position.jumpTo(600);
      await _shot('02-artist-scrolled');
    });
    await _pop();

    await _step('03-search', () async {
      (_type<MobileBottomBar>()!.widget as MobileBottomBar).onSelected(1);
      await _shot('03-search', settle: 1800);
      final c = _home.read<SpotifyProvider>().categories.first;
      unawaited(
        AppRoutes.contentNavigator!()!.push(
          MaterialPageRoute<void>(builder: (_) => CategoryScreen(category: c)),
        ),
      );
      await _shot('03-category', settle: 2000);
    });
    await _pop();

    await _step('05-settings', () async {
      unawaited(
        _root.push(
          MaterialPageRoute<void>(
            builder: (_) =>
                const SettingsScreen(category: SettingsCategory.appearance),
          ),
        ),
      );
      await _shot('05-settings', settle: 1800);
      await _tap(_find((e) => e.widget.key == const ValueKey('theme-mode')));
      await _shot('05-settings-menu');
    });

    await _step('09-queue', () async {
      unawaited(QueueSheet.show(_home));
      await _shot('09-queue', settle: 1500);
    });
    await _step('10-toast', () async {
      AppToast.show(
        _home,
        l10n.settingsNativeGlassNote,
        tone: ToastTone.success,
        actionLabel: l10n.commonClose,
        onAction: () {},
      );
      await _shot('10-toast');
      await _wait(8000);
    });
  }
  await _get('/done');
}

// again
