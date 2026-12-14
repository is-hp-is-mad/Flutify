import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/screens/player/lyrics/karaoke_line_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Per-frame cost of word-synced lyric lines: position updates repaint only
/// the active line; the glow on emphasized words is not re-laid out every
/// frame.
void main() {
  const activeLine = LyricLine(
    startTimeMs: 0,
    endTimeMs: 4000,
    words: 'Active line now',
    wordTimings: [
      LyricWord(startTimeMs: 0, endTimeMs: 1500, text: 'Active'),
      LyricWord(
        startTimeMs: 1500,
        endTimeMs: 1550,
        text: ' ',
        isWhitespace: true,
      ),
      LyricWord(startTimeMs: 1550, endTimeMs: 2500, text: 'line'),
      LyricWord(
        startTimeMs: 2500,
        endTimeMs: 2550,
        text: ' ',
        isWhitespace: true,
      ),
      LyricWord(startTimeMs: 2550, endTimeMs: 4000, text: 'now'),
    ],
  );
  const idleLine = LyricLine(
    startTimeMs: 4000,
    endTimeMs: 8000,
    words: 'Waiting line',
    wordTimings: [
      LyricWord(startTimeMs: 4000, endTimeMs: 6000, text: 'Waiting'),
      LyricWord(
        startTimeMs: 6000,
        endTimeMs: 6050,
        text: ' ',
        isWhitespace: true,
      ),
      LyricWord(startTimeMs: 6050, endTimeMs: 8000, text: 'line'),
    ],
  );

  Widget host(ValueNotifier<Duration> position, {required bool playing}) =>
      MaterialApp(
        theme: ThemeData.dark().copyWith(extensions: [FlutifyTokens.fallback]),
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: Column(
              children: [
                RepaintBoundary(
                  child: KaraokeLineView(
                    key: const ValueKey('active'),
                    line: activeLine,
                    position: position,
                    isPlaying: playing,
                    isActive: true,
                  ),
                ),
                RepaintBoundary(
                  child: KaraokeLineView(
                    key: const ValueKey('idle'),
                    line: idleLine,
                    position: position,
                    isPlaying: playing,
                    isActive: false,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  RenderObject wrapOf(WidgetTester tester, String key) => tester.renderObject(
    find
        .descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byWidgetPredicate(
            (w) => w.runtimeType.toString() == '_KaraokeWrap',
          ),
        )
        .first,
  );

  testWidgets('播放位置更新只让激活行重绘，未激活行不跟着重绘', (tester) async {
    final position = ValueNotifier<Duration>(const Duration(milliseconds: 500));
    addTearDown(position.dispose);
    // Paused: no per-frame ticker, only the position callback triggers repaints
    await tester.pumpWidget(host(position, playing: false));
    await tester.pump(const Duration(seconds: 2));
    expect(wrapOf(tester, 'active').debugNeedsPaint, isFalse);
    expect(wrapOf(tester, 'idle').debugNeedsPaint, isFalse);

    position.value = const Duration(milliseconds: 900);
    expect(wrapOf(tester, 'active').debugNeedsPaint, isTrue);
    expect(wrapOf(tester, 'idle').debugNeedsPaint, isFalse);

    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('强调字光晕按档位复用排版，不每帧重新 layout', (tester) async {
    final position = ValueNotifier<Duration>(Duration.zero);
    addTearDown(position.dispose);
    await tester.pumpWidget(host(position, playing: true));
    final before = KaraokeLineView.debugGlowLayoutCount;
    // "Active" (1.5s, 6 letters) and "now" (1.45s, 3 letters) are emphasized
    // words: the glow lasts past the end of the word until
    // 3.2s; run the whole process at 60Hz
    var frames = 0;
    for (var ms = 0; ms < 7300; ms += 16) {
      await tester.pump(const Duration(milliseconds: 16));
      frames++;
    }
    final layouts = KaraokeLineView.debugGlowLayoutCount - before;
    expect(layouts, greaterThan(0), reason: '强调字确实画了光晕');
    // 9 letters × at most 16 steps each up and down, far fewer than per-frame
    // re-layout (once per glowing letter per frame)
    expect(layouts, lessThanOrEqualTo(9 * 16 * 2));
    expect(layouts, lessThan(frames * 9 ~/ 5));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
