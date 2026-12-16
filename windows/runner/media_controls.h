#ifndef RUNNER_MEDIA_CONTROLS_H_
#define RUNNER_MEDIA_CONTROLS_H_

#include <flutter/binary_messenger.h>
#include <windows.h>

#include <memory>

// Windows system media controls (SMTC): the media card in the taskbar / lock
// screen / quick settings, and keyboard media keys. Also drives the taskbar
// button's thumbnail toolbar and progress bar (TaskbarThumbnail).
//
// MethodChannel `flutify/media_controls` (Dart side: lib/services/media_controls/windows_media_controls.dart):
//   Dart → native: setTrack({title, artist, album, artUrl, durationMs} | null),
//               setPlayback({playing, buffering, positionMs, canNext, canPrevious})
//   native → Dart: button("play" | "pause" | "stop" | "next" | "previous"), seek(milliseconds)
//
// SMTC events fire on a background thread; they are first posted back to the
// window thread with PostMessage, then HandleMessage forwards them to Dart.
class MediaControls {
 public:
  MediaControls(HWND window, flutter::BinaryMessenger* messenger);
  ~MediaControls();

  MediaControls(const MediaControls&) = delete;
  MediaControls& operator=(const MediaControls&) = delete;

  // Top-level window messages; returns true when it handled a message posted by
  // this class.
  bool HandleMessage(UINT message, WPARAM wparam, LPARAM lparam);

 private:
  struct Impl;
  std::unique_ptr<Impl> impl_;
};

#endif  // RUNNER_MEDIA_CONTROLS_H_
