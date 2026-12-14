#ifndef RUNNER_TASKBAR_LYRICS_H_
#define RUNNER_TASKBAR_LYRICS_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>

#include "taskbar_lyrics_state.h"

class TaskbarLyricsWindow;

// Taskbar lyrics (the native part of the former `任务栏歌词` project, merged
// into Flutify).
//
// MethodChannel `flutify/taskbar_lyrics` (Dart side: lib/services/taskbar_lyrics/taskbar_lyrics_channel.dart):
//   Dart → native: setEnabled(bool),
//               setStyle({mode, custom, accentOnDark, accentOnLight, opacity, labels{open, refetch, disable}}),
//               setTrack({title, artist} | null), setArt(Uint8List | null),
//               setLyrics({times: Int32List milliseconds, texts: [String], texts2: [String],
//                          wordIndex?: Int32List, wordData?: Int32List word timing} | null),
//               setPlayback({playing, positionMs})
//   native → Dart: event("previous" | "toggle" | "next" | "open" | "refetch" | "disable")
//
// When disabled, no window or thread is created; once enabled,
// TaskbarLyricsWindow drives the taskbar window on its own thread.
class TaskbarLyrics {
 public:
  TaskbarLyrics(HWND window, flutter::BinaryMessenger* messenger);
  ~TaskbarLyrics();

  TaskbarLyrics(const TaskbarLyrics&) = delete;
  TaskbarLyrics& operator=(const TaskbarLyrics&) = delete;

  // Top-level window messages; returns true when it handled an event posted by
  // the taskbar window.
  bool HandleMessage(UINT message, WPARAM wparam, LPARAM lparam);

 private:
  void OnMethodCall(const flutter::MethodCall<flutter::EncodableValue>& call,
                    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  void SetEnabled(bool enabled);

  HWND window_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  ULONG_PTR gdiplus_token_ = 0;
  taskbar_lyrics::Shared shared_;
  std::unique_ptr<TaskbarLyricsWindow> lyrics_window_;
};

#endif  // RUNNER_TASKBAR_LYRICS_H_
