#ifndef RUNNER_TASKBAR_LYRICS_WINDOW_H_
#define RUNNER_TASKBAR_LYRICS_WINDOW_H_

#include <windows.h>

#include <atomic>
#include <memory>
#include <string>
#include <thread>
#include <vector>

#include "gdiplus_include.h"
#include "taskbar_lyrics_painter.h"
#include "taskbar_lyrics_state.h"
#include "taskbar_widget_locator.h"

// The lyrics window embedded in the Windows taskbar (Shell_TrayWnd).
//
// Its placement adapts to the taskbar layout (registry / APPBAR state is
// re-checked every second, so it follows the user's setting changes):
// - Windows 11 with centered taskbar icons: shown on the left, right of the
//   weather widget and left of the centered icon area;
// - Windows 10, or Windows 11 with left-aligned icons: shown on the right,
//   between the last app button and the system tray;
// - Buttons are never covered: with many windows open the lyrics slide into
//   free room, get narrower, shrink to a small icon, and hide last;
// - Taskbar on the left / right of the screen (vertical): the feature is
//   disabled automatically (window hidden), and restores itself once moved
//   back to the bottom / top.
//
// Threading: the windows run on their own thread with their own message loop.
// A child window attached cross-process under the taskbar shares an input
// queue with Explorer, so on the Flutter main thread the taskbar would stall
// whenever the app is busy. The thread has two windows:
// - Host window: a hidden top-level window holding the timers and the context
//   menu (the menu needs a top-level window that can come to the foreground);
// - Lyrics window: a layered child window (UpdateLayeredWindow pushes whole
//   ARGB frames), recreated automatically after Explorer restarts.
// Adaptive frame rate: about 60fps during line-change animation, about 30fps
// during the word-by-word sweep, 10fps at rest, skipping frames when nothing
// changed; hidden at 4fps when there is no track.
class TaskbarLyricsWindow {
 public:
  // [app_window]: the Flutter main window; user actions are posted to it as
  // kEventMessage. [shared] must outlive this object.
  TaskbarLyricsWindow(HWND app_window, taskbar_lyrics::Shared* shared);
  ~TaskbarLyricsWindow();

  TaskbarLyricsWindow(const TaskbarLyricsWindow&) = delete;
  TaskbarLyricsWindow& operator=(const TaskbarLyricsWindow&) = delete;

  // Shared state was updated: refresh a frame now (without waiting for the next
  // timer tick).
  void Wake();

 private:
  void ThreadMain(HANDLE ready);
  static LRESULT CALLBACK HostProc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam);
  static LRESULT CALLBACK LyricProc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam);
  LRESULT OnLyricMessage(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam);

  void Tick();
  void SyncState();
  void DecodeArt(const std::vector<uint8_t>& bytes);
  bool EnsureEmbedded();
  void Housekeep();
  void Reflow(bool force);
  void NoteLayout(const TaskbarWidgetLocator::Bounds& bounds, bool measured, int width);
  // Taskbar on the left / right edge of the screen (vertical): taskbar lyrics
  // are disabled then.
  bool DetectVerticalTaskbar();
  // Whether taskbar icons are centered (Win11 TaskbarAl=1; Win10 has no such
  // key, treated as left-aligned).
  bool IconsCentered() const;
  bool IsXamlTaskbar() const;
  int MeasureWidgetRight(const RECT& tray, int rebar_left);
  int ScanWidgetRight(const RECT& tray, int rebar_left);
  void SampleBackground();
  void UpdateHover();
  void Render();
  bool EnsureSurface(int width, int height);
  void Push();
  void SetInterval(UINT ms);
  void ShowMenu();
  void Post(taskbar_lyrics::Event event);
  Gdiplus::Color TextColor() const;
  int64_t PositionMs() const;

  HWND app_window_;
  taskbar_lyrics::Shared* shared_;
  std::thread thread_;
  std::atomic<HWND> host_{nullptr};
  HWND lyric_ = nullptr;
  HWND tray_ = nullptr;

  std::unique_ptr<TaskbarLyricsPainter> painter_;
  TaskbarWidgetLocator locator_;

  // ---- Local copies of the shared state (read and written only on the window thread) ----
  uint64_t track_version_ = ~0ull, art_version_ = ~0ull, lyrics_version_ = ~0ull, style_version_ = ~0ull;
  bool has_track_ = false;
  std::wstring title_, artist_;
  std::unique_ptr<Gdiplus::Bitmap> art_;
  std::vector<taskbar_lyrics::LyricLine> lines_;
  bool playing_ = false;
  bool mute_button_ = false;
  bool muted_ = false;
  int64_t anchor_ms_ = 0;
  ULONGLONG anchor_tick_ = 0;
  taskbar_lyrics::Style style_;
  taskbar_lyrics::Labels labels_;

  // ---- Layout (physical pixels, relative to the taskbar's top-left) ----
  double scale_ = 1.0;
  int x_ = 0, y_ = 0, width_ = 300, height_ = 40;
  bool compact_ = false;  // only room for a small icon
  std::wstring layout_note_;
  ULONGLONG tray_since_ = 0;  // when the lyrics were put on this taskbar
  // Where the painted content ends; the empty rest of the window belongs to the
  // taskbar (no hover, no clicks)
  int content_width_ = 0;
  ULONGLONG last_housekeep_ = 0;
  bool dark_text_ = false;        // automatic colors: dark text on a light taskbar
  bool vertical_taskbar_ = false;  // vertical taskbar: feature disabled (window hidden, re-checked every second)

  // ---- Interaction ----
  bool hover_ = false;
  TaskbarLyricsPainter::Button hovered_button_ = TaskbarLyricsPainter::Button::kNone;
  bool control_active_ = false;
  TaskbarLyricsPainter::ControlLayout layout_{};

  // ---- Line-change animation ----
  int display_index_ = -2;
  ULONGLONG anim_start_ = 0;

  // ---- Word-by-word sweep ----
  // The current line is sweeping (playing and a word is being sung / the next
  // word is about to start / a word is still lifting): repaint at a moderate
  // frame rate meanwhile
  bool karaoke_running_ = false;
  // Each current-line word's lift progress (0 ~ 1, eased), recomputed every
  // frame and handed to painting
  std::vector<float> karaoke_lifts_;

  // ---- Drawing surface (32bpp premultiplied DIB, recreated when the size changes) ----
  HDC surface_dc_ = nullptr;
  HBITMAP surface_bitmap_ = nullptr;
  HGDIOBJ surface_old_ = nullptr;
  void* surface_bits_ = nullptr;
  int surface_width_ = 0, surface_height_ = 0;
  std::wstring frame_signature_;
  UINT interval_ = 0;
};

#endif  // RUNNER_TASKBAR_LYRICS_WINDOW_H_
