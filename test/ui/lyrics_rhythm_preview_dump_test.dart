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

/// The 0.19.459 envelope, copied here to render the "before" side.
class _OldFollower {
  double _target = 0, _pulse = 0, _energy = 0, _mix = 0;
  double get zoom => _mix * (0.035 * _pulse + 0.02 * _energy);
  double advance(double ms, RhythmSample r) {
    _target *= math.exp(-ms / 300);
    if (r.live) _target = math.max(_target, r.beat);
    _pulse +=
        (_target - _pulse) * (_target > _pulse ? math.min(1.0, ms / 70) : 1.0);
    _energy += ((r.live ? r.energy : 0.0) - _energy) * math.min(1, ms / 300);
    _mix += ((r.live ? 1.0 : 0.0) - _mix) * math.min(1, ms / 350);
    return 1.0 + _mix * (-0.4 + 2.0 * _energy + 0.8 * _pulse);
  }
}

typedef _State = ({double phase, double zoom, double glow});

Widget _frame(ui.Image cover, _State s, Size size) => SizedBox.fromSize(
  size: size,
  child: CustomPaint(
    painter: LiquidArtworkPainter(
      phase: ValueNotifier<double>(s.phase),
      fade: const AlwaysStoppedAnimation<double>(1),
      image: cover,
      zoom: ValueNotifier<double>(s.zoom),
      glow: ValueNotifier<double>(s.glow),
    ),
  ),
);

void main() {
  testWidgets('dump lyrics rhythm preview', (tester) async {
    addTearDown(tester.view.reset);
    final cover = (await tester.runAsync(_cover))!;

    // 120 bpm, every other beat stronger, steady loudness; 24 frames a second
    // as the Android background draws.
    const fps = 24;
    const ms = 1000 / fps;
    final before = <_State>[];
    final after = <_State>[];
    final oldF = _OldFollower();
    final newF = RhythmFollower();
    var oldPhase = 37.0;
    var newPhase = 37.0;
    for (var n = -3 * fps; n < 2 * fps; n++) {
      final index = n + 3 * fps;
      final onBeat = index % (fps ~/ 2) == 0;
      final strong = (index ~/ (fps ~/ 2)).isEven;
      final reading = RhythmSample(
        beat: onBeat ? (strong ? 1.0 : 0.6) : 0,
        energy: 0.7,
        live: true,
      );
      oldPhase += ms / 1000 * oldF.advance(ms, reading);
      newPhase +=
          ms /
          1000 *
          newF.advance(Duration(microseconds: (ms * 1000).round()), reading);
      if (n >= 0) {
        before.add((phase: oldPhase, zoom: oldF.zoom, glow: 0));
        after.add((phase: newPhase, zoom: newF.zoom, glow: newF.glow));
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
      const chunk = 4000;
      final total = (text.length + chunk - 1) ~/ chunk;
      for (var i = 0; i < total; i++) {
        final end = math.min((i + 1) * chunk, text.length);
        // ignore: avoid_print
        print('RHYTHM_PNG $name $i/$total ${text.substring(i * chunk, end)}');
      }
    }

    const small = Size(180, 320);
    for (var i = 0; i < after.length; i++) {
      await dump(
        'f${i.toString().padLeft(2, '0')}',
        Row(
          children: [
            _frame(cover, before[i], small),
            const SizedBox(width: 12),
            _frame(cover, after[i], small),
          ],
        ),
        const Size(372, 320),
      );
    }
    // ignore: avoid_print
    print(
      'RHYTHM_VALUES ${[for (final s in after) '${s.zoom.toStringAsFixed(3)}/${s.glow.toStringAsFixed(3)}'].join(' ')}',
    );
  });
}
