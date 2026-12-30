#ifndef RUNNER_TASKBAR_WIDGET_LOCATOR_H_
#define RUNNER_TASKBAR_WIDGET_LOCATOR_H_

#include <windows.h>

#include <atomic>
#include <mutex>
#include <thread>
#include <vector>

#include "taskbar_lyrics_placement.h"

// Reads the taskbar's actual button bounds on a background MTA thread, so
// cross-process UIA never blocks painting.
// Win11's ReBarWindow32 doesn't contain all app icons, so it can't be used to
// find the empty area.
// Takes a new snapshot once per second with one cached request, so it
// re-measures after apps open / close; it doesn't depend on localized names.
// The classic taskbar (Win10, or brought back on Win11 by StartAllBack /
// ExplorerPatcher) names nothing the way the new one does: there every button
// counts, plus the windows other programs put into the taskbar.
class TaskbarWidgetLocator {
 public:
  // Unavailable (UIA failed / not measured yet)
  static constexpr int kUnknown = -1;
  // Confirmed there is no widget
  static constexpr int kNone = 0;

  TaskbarWidgetLocator() = default;
  ~TaskbarWidgetLocator();

  TaskbarWidgetLocator(const TaskbarWidgetLocator&) = delete;
  TaskbarWidgetLocator& operator=(const TaskbarWidgetLocator&) = delete;

  void Start();
  void Stop();

  struct Bounds {
    HWND taskbar = nullptr;
    int width = 0;
    int height = 0;
    // Physical pixels, relative to the taskbar's left edge.
    int widget_left = kUnknown;
    int widget_right = kUnknown;
    int icons_left = kUnknown;
    int icons_right = kUnknown;
    int tray_left = kUnknown;
    bool classic = false;
    // App buttons found (0 can also mean that this taskbar can't be read)
    int app_buttons = 0;
    // Everything the lyrics must not cover
    std::vector<taskbar_lyrics::Span> occupied;
  };
  Bounds bounds() const;

 private:
  void Run();

  std::thread thread_;
  std::atomic<bool> running_{false};
  mutable std::mutex mutex_;
  Bounds bounds_;
};

#endif  // RUNNER_TASKBAR_WIDGET_LOCATOR_H_
