import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/shortcut_settings.dart';
import 'package:flutify_app/models/super_screen_settings.dart';
import 'package:flutify_app/services/super_screen/super_screen_state.dart';
import 'package:flutify_app/ui/super_screen_mirror_app.dart';
import 'package:flutify_app/ui/widgets/super_screen/super_line_text.dart';
import 'package:flutify_app/ui/widgets/super_screen/super_screen_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const lines = [
    LyricLine(startTimeMs: 1000, words: 'first line', translation: '第一句'),
    LyricLine(startTimeMs: 2000, words: 'second line', translation: '第二句'),
    LyricLine(startTimeMs: 3000, words: 'third line'),
  ];

  SuperScreenState stateWith(
    SuperScreenSettings settings, {
    List<LyricLine> lyrics = lines,
    int positionMs = 2500,
    bool rear = false,
    bool karaoke = false,
  }) {
    final state = SuperScreenState(clockMs: () => 0);
    [
      SuperScreenState.displayMessage(rear: rear),
      SuperScreenState.styleMessage(
        settings: settings.copyWith(animation: SuperScreenAnimation.none),
        shortcuts: const ShortcutSettings(),
        coverColor: null,
        accent: 0xFF1ED760,
        locale: 'zh',
        reduceMotion: true,
      ),
      SuperScreenState.trackMessage(
        const SuperScreenTrack(title: 'Song', artist: 'Singer', durationMs: 9),
      ),
      SuperScreenState.lyricsMessage(lyrics, karaoke: karaoke),
      SuperScreenState.playbackMessage(playing: false, positionMs: positionMs),
    ].forEach(state.apply);
    addTearDown(state.dispose);
    return state;
  }

  Future<void> pump(
    WidgetTester tester,
    SuperScreenState state, {
    Size size = const Size(1280, 720),
    double ratio = 1,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = ratio;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: SuperScreenView(
          state: state,
          backdrop: const ColoredBox(color: Colors.indigo),
          idleText: 'nothing plays',
        ),
      ),
    );
    await tester.pump();
  }

  List<String> texts(WidgetTester tester) => [
    for (final line in tester.widgetList<SuperLineText>(
      find.byType(SuperLineText),
    ))
      line.text,
  ];

  testWidgets('can keep words hidden until they are sung', (tester) async {
    const timed = [
      LyricLine(
        startTimeMs: 1000,
        words: 'one two',
        wordTimings: [
          LyricWord(startTimeMs: 1000, endTimeMs: 1400, text: 'one '),
          LyricWord(startTimeMs: 1500, endTimeMs: 1900, text: 'two'),
        ],
      ),
      LyricLine(startTimeMs: 2000, words: 'plain line'),
      LyricLine(startTimeMs: 3000, words: 'third line'),
    ];
    const settings = SuperScreenSettings(revealWords: true);
    await pump(
      tester,
      stateWith(settings, lyrics: timed, positionMs: 1200, karaoke: true),
    );
    // The next line would give away what comes.
    expect(texts(tester), ['one two']);
    expect(
      tester.widget<SuperLineText>(find.byType(SuperLineText)).reveal,
      isTrue,
    );

    // Nothing to hide without word timings.
    await pump(
      tester,
      stateWith(settings, lyrics: timed, positionMs: 2500, karaoke: true),
    );
    expect(texts(tester), ['plain line', 'third line']);
    await pump(tester, stateWith(settings, lyrics: timed, positionMs: 1200));
    expect(texts(tester), ['one two', 'plain line']);
  });

  testWidgets('shows the lines that are switched on', (tester) async {
    await pump(tester, stateWith(const SuperScreenSettings()));
    expect(texts(tester), ['second line', '第二句', 'third line']);
    expect(find.text('Song'), findsOneWidget);

    await pump(
      tester,
      stateWith(
        const SuperScreenSettings(
          showPrevious: true,
          showNext: false,
          showTranslation: false,
          showTitle: false,
        ),
      ),
    );
    expect(texts(tester), ['first line', 'second line']);
    expect(find.text('Song'), findsNothing);
  });

  testWidgets('minimal shows the current line and nothing else', (
    tester,
  ) async {
    await pump(
      tester,
      stateWith(
        const SuperScreenSettings(
          minimal: true,
          showPrevious: true,
          showClock: true,
          showProgress: true,
        ),
      ),
    );
    expect(texts(tester), ['second line']);
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('shows the track before the first line and without lyrics', (
    tester,
  ) async {
    await pump(tester, stateWith(const SuperScreenSettings(), positionMs: 0));
    expect(texts(tester), ['Song', 'Singer', 'first line']);
    await pump(
      tester,
      stateWith(const SuperScreenSettings(), lyrics: const []),
    );
    expect(texts(tester), ['Song', 'Singer']);
  });

  testWidgets('shows the idle text while nothing plays', (tester) async {
    final state = SuperScreenState(clockMs: () => 0);
    addTearDown(state.dispose);
    await pump(tester, state);
    expect(texts(tester), ['nothing plays']);
  });

  // The rear displays of the Xiaomi 17 Pro and 17 Pro Max.
  for (final size in const [Size(904, 572), Size(976, 596)]) {
    testWidgets('fits the rear display $size beside the cameras', (
      tester,
    ) async {
      const long = LyricLine(
        startTimeMs: 0,
        words: 'an unusually long line of lyrics that has to wrap somewhere',
        translation: '一句特别长的歌词，它必须要在什么地方换行才能放得下',
      );
      await pump(
        tester,
        stateWith(
          const SuperScreenSettings(
            showPrevious: true,
            showClock: true,
            showProgress: true,
            fontScale: 200,
          ),
          lyrics: const [
            LyricLine(startTimeMs: 0, words: 'before'),
            long,
            LyricLine(startTimeMs: 9000, words: 'after'),
          ],
          rear: true,
        ),
        size: size,
        ratio: 2.8125,
      );
      expect(tester.takeException(), isNull);
      final width = size.width / 2.8125;
      for (final element in find.byType(SuperLineText).evaluate()) {
        final rect = tester.getRect(find.byWidget(element.widget));
        expect(rect.left, greaterThanOrEqualTo(width * 0.303));
        expect(rect.right, lessThanOrEqualTo(width));
        expect(rect.bottom, lessThanOrEqualTo(size.height / 2.8125));
      }
    });
  }

  testWidgets('follows playback from line to line', (tester) async {
    var now = 0;
    final state = SuperScreenState(clockMs: () => now);
    addTearDown(state.dispose);
    [
      SuperScreenState.trackMessage(
        const SuperScreenTrack(title: 'S', artist: '', durationMs: 9000),
      ),
      SuperScreenState.styleMessage(
        settings: const SuperScreenSettings(
          minimal: true,
          animation: SuperScreenAnimation.none,
        ),
        shortcuts: const ShortcutSettings(),
        coverColor: null,
        accent: 0xFFFFFFFF,
        locale: 'en',
        reduceMotion: false,
      ),
      SuperScreenState.lyricsMessage(lines),
      SuperScreenState.playbackMessage(playing: true, positionMs: 1000),
    ].forEach(state.apply);
    await pump(tester, state);
    expect(texts(tester), ['first line']);
    now = 1100;
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(texts(tester), ['second line']);
    // Takes the timer down before the test ends.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('text is as large as fits and never breaks a word', (
    tester,
  ) async {
    const style = TextStyle(height: 1.2);
    double fit(String text, Size box) =>
        SuperLineText.fit(text: text, style: style, box: box, max: 200);
    expect(fit('hi', const Size(2000, 1000)), 200);
    final size = fit('incomprehensibilities', const Size(300, 1000));
    // The test font is as wide as it is high.
    expect(size, closeTo(300 / 21, 0.5));
    expect(fit('x', Size.zero), 1);
    // Han characters break anywhere: two lines of four beat one of eight.
    expect(fit('昨夜的风还没有停', const Size(400, 260)), closeTo(100, 1));
  });

  test('words are found in the line, or the sweep is left out', () {
    const line = LyricLine(
      startTimeMs: 0,
      words: 'la la land',
      wordTimings: [
        LyricWord(text: 'la ', startTimeMs: 0, endTimeMs: 100),
        LyricWord(text: 'la ', startTimeMs: 100, endTimeMs: 200),
        LyricWord(text: 'land', startTimeMs: 200, endTimeMs: 400),
      ],
    );
    final words = SuperWord.of(line);
    expect(words.map((w) => w.start), [0, 3, 6]);
    expect(words.last.progressAt(300), 0.5);
    expect(SuperWord.of(line.copyWith(words: 'something else')), isEmpty);
  });

  testWidgets('fills the words that have been sung', (tester) async {
    final painter = TextPainter(
      text: const TextSpan(text: 'ab cd', style: TextStyle(fontSize: 10)),
      textDirection: TextDirection.ltr,
    )..layout();
    addTearDown(painter.dispose);
    final line = SuperLinePainter(
      painter: painter,
      dimPainter: painter,
      words: const [
        SuperWord(start: 0, end: 2, startMs: 0, endMs: 100),
        SuperWord(start: 3, end: 5, startMs: 100, endMs: 200),
      ],
      positionMs: null,
    );
    expect(line.sungAt(0), isEmpty);
    expect(line.sungAt(50).single.right, 10);
    expect(line.sungAt(150).map((r) => r.right), [20, 40]);
  });

  testWidgets('the app on another display draws what it is sent', (
    tester,
  ) async {
    final state = SuperScreenState(clockMs: () => 0);
    addTearDown(state.dispose);
    await tester.pumpWidget(
      SuperScreenMirrorApp(state: state, onCommand: (_) {}),
    );
    await tester.pump();
    stateWith(const SuperScreenSettings()).snapshot().forEach(state.apply);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(texts(tester), contains('second line'));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('another display waits a moment before it says it is idle', (
    tester,
  ) async {
    final state = SuperScreenState(clockMs: () => 0);
    addTearDown(state.dispose);
    await tester.pumpWidget(
      SuperScreenMirrorApp(state: state, onCommand: (_) {}),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(texts(tester).join(), isEmpty);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(texts(tester).join(), contains('Flutify'));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
