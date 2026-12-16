#ifndef RUNNER_TASKBAR_THUMBNAIL_H_
#define RUNNER_TASKBAR_THUMBNAIL_H_

#include <windows.h>

#include <cstdint>
#include <functional>
#include <string>
#include <utility>

struct ITaskbarList3;

// Playback controls and progress on the app's taskbar button:
// - the thumbnail toolbar (previous / play-pause / next) shown under the
//   window preview when the mouse hovers over the taskbar icon;
// - the progress bar drawn on the taskbar icon itself (paused: yellow).
//
// Fed by MediaControls from the same `flutify/media_controls` calls as SMTC.
// Everything runs on the window thread.
class TaskbarThumbnail {
 public:
  // [on_button] receives "previous" | "play" | "pause" | "next".
  TaskbarThumbnail(HWND window, std::function<void(const char*)> on_button);
  ~TaskbarThumbnail();

  TaskbarThumbnail(const TaskbarThumbnail&) = delete;
  TaskbarThumbnail& operator=(const TaskbarThumbnail&) = delete;

  // A track is shown (duration in milliseconds, 0 when unknown) or cleared.
  void SetTrack(bool has_track, int64_t duration_ms);
  void SetPlayback(bool playing, bool buffering, int64_t position_ms, bool can_previous, bool can_next);

  // Top-level window messages; returns true only for messages that belong to
  // this class alone (thumbnail button clicks and its own timer).
  bool HandleMessage(UINT message, WPARAM wparam, LPARAM lparam);

 private:
  enum Icon { kPrevious = 0, kPlay, kPause, kNext, kIconCount };

  void Attach();
  void CreateIcons();
  void DestroyIcons();
  void UpdateButtons();
  void UpdateProgress();
  void SyncTimer();
  int64_t CurrentPosition() const;

  HWND window_;
  std::function<void(const char*)> on_button_;
  UINT taskbar_created_message_ = 0;
  ITaskbarList3* taskbar_ = nullptr;
  bool buttons_added_ = false;
  bool timer_running_ = false;
  ULONG_PTR gdiplus_token_ = 0;
  HICON icons_[kIconCount] = {};
  // Glyphs were drawn for the light taskbar (dark glyphs).
  bool light_theme_ = false;
  std::wstring tips_[kIconCount];

  bool has_track_ = false;
  bool playing_ = false;
  bool can_previous_ = false;
  bool can_next_ = false;
  int64_t duration_ms_ = 0;
  int64_t position_ms_ = 0;
  // GetTickCount64 when position_ms_ was reported, to advance it while playing.
  uint64_t position_at_ = 0;
};

#endif  // RUNNER_TASKBAR_THUMBNAIL_H_
