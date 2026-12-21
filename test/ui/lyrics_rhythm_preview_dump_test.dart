// Temporary: renders before / after frames of the lyrics background rhythm
// and prints them as base64 PNG, for the comparison pictures of the change.
// Removed again before merging.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutify_app/services/audio/audio_rhythm.dart';
import 'package:flutify_app/ui/widgets/liquid_artwork_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ui.Image> _cover() {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, 128, 128),
    Paint()..color = const Color(0xFF1B2A6B),
  );
  const blobs = [
    (Offset(30, 34), 34.0, Color(0xFFFF4F8B)),
    (Offset(96, 40), 30.0, Color(0xFFFFC93C)),
    (Offset(70, 100), 38.0, Color(0xFF2EC4B6)),
    (Offset(20, 110), 22.0, Color(0xFF9B5DE5)),
  ];
  for (final (center, radius, color) in blobs) {
    canvas.drawCircle(center, radius, Paint()..color = color);
  }
  return recorder.endRecording().toImage(128, 128);
}

Widget _frame(ui.Image cover, double phase, double pulse, Size size) =>
    SizedBox.fromSize(
      size: size,
      child: CustomPaint(
        painter: LiquidArtworkPainter(
          phase: ValueNotifier<double>(phase),
          fade: const AlwaysStoppedAnimation<double>(1),
          image: cover,
          pulse: ValueNotifier<double>(pulse),
        ),
      ),
    );

void main() {
  testWidgets('dump lyrics rhythm preview', (tester) async {
    addTearDown(tester.view.reset);
    final cover = (await tester.runAsync(_cover))!;
    const start = 37.0;
    const times = [0.0, 0.1, 0.25, 0.5, 0.6, 0.75];

    // After: a 120 bpm track (beat every 0.5 s), read every 33 ms.
    final follower = RhythmFollower();
    final after = <(double, double)>[];
    var phase = start;
    const step = Duration(milliseconds: 33);
    var next = 0;
    for (var t = -3.0; next < times.length; t += 0.033) {
      final onBeat = (t % 0.5) < 0.033 || (t % 0.5) > 0.5 - 1e-9;
      final reading = RhythmSample(
        beat: onBeat ? 0.9 : 0,
        energy: 0.7,
        live: true,
      );
      phase += 0.033 * follower.advance(step, reading);
      if (t >= times[next] - 1e-6) {
        after.add((phase, follower.pulse));
        next++;
      }
    }

    Future<void> dump(String name, Widget child, Size size) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      final key = GlobalKey();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: RepaintBoundary(
            key: key,
            child: ColoredBox(color: Colors.black, child: child),
          ),
        ),
      );
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final bytes = await tester.runAsync(() async {
        final image = await boundary.toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      });
      final text = base64Encode(bytes!);
      const chunk = 2000;
      final total = (text.length + chunk - 1) ~/ chunk;
      for (var i = 0; i < total; i++) {
        final end = math.min((i + 1) * chunk, text.length);
        // ignore: avoid_print
        print('RHYTHM_PNG $name $i/$total ${text.substring(i * chunk, end)}');
      }
    }

    const small = Size(180, 320);
    await dump(
      'strip',
      Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                for (final t in times)
                  Padding(
                    padding: const EdgeInsets.all(4),
                    child: _frame(cover, start + t, 0, small),
                  ),
              ],
            ),
            Row(
              children: [
                for (final (p, pulse) in after)
                  Padding(
                    padding: const EdgeInsets.all(4),
                    child: _frame(cover, p, pulse, small),
                  ),
              ],
            ),
          ],
        ),
      ),
      const Size(1144, 672),
    );

    const big = Size(360, 640);
    await dump(
      'pair',
      Row(
        children: [
          _frame(cover, start, 0, big),
          const SizedBox(width: 16),
          _frame(cover, after.first.$1, after.first.$2, big),
        ],
      ),
      const Size(736, 640),
    );
  });
}
