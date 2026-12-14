import 'package:flutify_app/ui/widgets/marquee_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'a long title requests no frames while it rests before scrolling',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Center(
            child: SizedBox(
              width: 120,
              child: MarqueeText(
                text:
                    'A very long track title that has to scroll across the bar',
              ),
            ),
          ),
        ),
      );
      // Measuring and configuring take one frame each
      await tester.pump();
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);

      // The picture doesn't change during the idle period, so it should not
      // repaint every frame
      await tester.binding.delayed(const Duration(seconds: 3));
      expect(tester.binding.hasScheduledFrame, isFalse);

      // Scrolling starts after the idle period and keeps producing frames
      await tester.binding.delayed(const Duration(seconds: 2));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.binding.hasScheduledFrame, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
