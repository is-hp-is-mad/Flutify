import 'package:flutify_app/ui/shell/shell_layout_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The two right-panel panes: "Now Playing" toggles with the playback state
/// key and "Play queue" with the queue key, independently.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('playback status key toggles the now-playing panel', () {
    final layout = ShellLayoutController();
    expect(
      layout.playbackStatusVisible,
      isTrue,
    ); // The docked right panel opens on "Now Playing" by default

    layout.togglePlaybackStatus();
    expect(layout.rightPanelVisible, isFalse);

    layout.togglePlaybackStatus();
    expect(layout.panel, RightPanel.nowPlaying);
    expect(layout.playbackStatusVisible, isTrue);
  });

  test(
    'queue key switches panels instead of closing, and closes its own panel',
    () {
      final layout = ShellLayoutController();
      layout.togglePanel(RightPanel.queue);
      expect(layout.isShowing(RightPanel.queue), isTrue);
      expect(layout.playbackStatusVisible, isFalse);

      // Pressing the playback state key while the queue is shown switches to "Now
      // Playing" instead of closing
      layout.togglePlaybackStatus();
      expect(layout.rightPanelVisible, isTrue);
      expect(layout.panel, RightPanel.nowPlaying);

      layout.togglePanel(RightPanel.queue);
      layout.togglePanel(RightPanel.queue);
      expect(layout.rightPanelVisible, isFalse);

      // The "Play queue" entry inside the pane: always opens, never closes by
      // mistake
      layout.switchPanel(RightPanel.queue);
      expect(layout.isShowing(RightPanel.queue), isTrue);
      layout.switchPanel(RightPanel.queue);
      expect(layout.isShowing(RightPanel.queue), isTrue);
    },
  );

  test('lyrics expansion is remembered across launches', () async {
    final layout = ShellLayoutController();
    await Future<void>.delayed(Duration.zero);
    expect(layout.lyricsExpanded, isFalse);
    layout.toggleLyricsExpanded();
    expect(layout.lyricsExpanded, isTrue);

    final restored = ShellLayoutController();
    await Future<void>.delayed(Duration.zero);
    expect(restored.lyricsExpanded, isTrue);
  });
}
