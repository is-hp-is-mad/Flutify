import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutify_app/l10n/app_locale.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/shortcut_settings.dart';
import 'package:flutify_app/models/super_screen_settings.dart';
import 'package:flutify_app/services/super_screen/super_screen_state.dart';
import 'package:flutify_app/ui/super_screen_mirror_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Uint8List> cover() async {
  final r = ui.PictureRecorder();
  final c = Canvas(r);
  c.drawRect(
    const Rect.fromLTWH(0, 0, 300, 300),
    Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFFB8336A), Color(0xFF26408B), Color(0xFFF2A65A)],
      ).createShader(const Rect.fromLTWH(0, 0, 300, 300)),
  );
  c.drawCircle(const Offset(190, 120), 70, Paint()..color = Colors.white70);
  final i = await r.endRecording().toImage(300, 300);
  return (await i.toByteData(
    format: ui.ImageByteFormat.png,
  ))!.buffer.asUint8List();
}

void main() {
  const lines = [
    LyricLine(
      startTimeMs: 0,
      words: '昨夜的风还没有停',
      translation: 'Last night\'s wind has not stopped',
    ),
    LyricLine(
      startTimeMs: 5000,
      words: 'And I keep walking through the quiet streets',
      translation: '我还走在安静的街上',
      wordTimings: [
        LyricWord(text: 'And ', startTimeMs: 5000, endTimeMs: 5300),
        LyricWord(text: 'I ', startTimeMs: 5300, endTimeMs: 5500),
        LyricWord(text: 'keep ', startTimeMs: 5500, endTimeMs: 6000),
        LyricWord(text: 'walking ', startTimeMs: 6000, endTimeMs: 7000),
        LyricWord(text: 'through ', startTimeMs: 7000, endTimeMs: 7500),
        LyricWord(text: 'the ', startTimeMs: 7500, endTimeMs: 7700),
        LyricWord(text: 'quiet ', startTimeMs: 7700, endTimeMs: 8300),
        LyricWord(text: 'streets', startTimeMs: 8300, endTimeMs: 9000),
      ],
    ),
    LyricLine(startTimeMs: 10000, words: '等天亮再回家'),
  ];

  Future<void> shot(
    WidgetTester tester,
    String name,
    Size size,
    double ratio,
    SuperScreenSettings settings, {
    bool rear = false,
    int positionMs = 6500,
    bool hint = false,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = ratio;
    final state = SuperScreenState(clockMs: () => 0);
    final art = await tester.runAsync(cover);
    [
      SuperScreenState.displayMessage(rear: rear),
      SuperScreenState.styleMessage(
        settings: settings,
        shortcuts: const ShortcutSettings(),
        coverColor: 0xFF3A2A5E,
        accent: 0xFF7CE0A0,
        locale: 'zh',
        reduceMotion: true,
      ),
      SuperScreenState.trackMessage(
        const SuperScreenTrack(
          title: '安静的街',
          artist: '示例歌手',
          durationMs: 20000,
        ),
      ),
      SuperScreenState.artMessage(art),
      SuperScreenState.lyricsMessage(lines, karaoke: true),
      SuperScreenState.playbackMessage(playing: false, positionMs: positionMs),
    ].forEach(state.apply);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: SuperScreenMirrorApp(state: state, onCommand: (_) {}),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }
    if (!hint) {
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.runAsync(() async {
      final b =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await b.toImage(pixelRatio: ratio * 900 / size.width);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory('/tmp/render').createSync();
      File(
        '/tmp/render/$name.png',
      ).writeAsBytesSync(data!.buffer.asUint8List());
    });
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  testWidgets('render', (tester) async {
    AppLocale.supportedLocales;
    await tester.runAsync(() async {
      Future<void> load(String family, List<String> files) async {
        final loader = FontLoader(family);
        for (final f in files) {
          loader.addFont(rootBundle.load(f));
        }
        await loader.load();
      }

      await load('MiSans', [
        for (final w in ['Regular', 'Medium', 'Demibold', 'Bold'])
          'assets/fonts/MiSans/MiSans-$w.ttf',
      ]);
      await load('MaterialIcons', ['fonts/MaterialIcons-Regular.otf']);
    });
    addTearDown(tester.view.reset);
    const d = SuperScreenSettings();
    const pc = Size(1920, 1080);
    await shot(tester, 'pc_default', pc, 1.25, d, hint: true);
    await shot(
      tester,
      'pc_all',
      pc,
      1.25,
      d.copyWith(
        showPrevious: true,
        showClock: true,
        showProgress: true,
        align: SuperScreenAlign.left,
      ),
    );
    await shot(
      tester,
      'pc_minimal',
      pc,
      1.25,
      d.copyWith(minimal: true, background: SuperScreenBackground.black),
    );
    await shot(
      tester,
      'phone',
      const Size(2608, 1200),
      2.8,
      d.copyWith(
        background: SuperScreenBackground.color,
        textColor: SuperScreenTextColor.cover,
      ),
      positionMs: 1000,
    );
    await shot(
      tester,
      'rear',
      const Size(976, 596),
      2.8125,
      d,
      rear: true,
      hint: true,
    );
    await shot(
      tester,
      'rear_minimal',
      const Size(904, 572),
      2.8125,
      d.copyWith(minimal: true),
      rear: true,
      positionMs: 1000,
    );
  });
}
