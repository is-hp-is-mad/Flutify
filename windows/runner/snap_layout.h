#ifndef RUNNER_SNAP_LAYOUT_H_
#define RUNNER_SNAP_LAYOUT_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <optional>

// Windows 11 Snap Layouts: the snap picker that pops up when the mouse rests
// on the maximize button.
//
// The system shows it only when the top-level window returns HTMAXBUTTON for
// WM_NCHITTEST, but this app's maximize button is drawn by Flutter:
// 1. Dart sends the position of the custom maximize button (logical pixels,
//    relative to the Flutter view) through setMaximizeButton on
//    `flutify/window` (null when the button is hidden);
// 2. In that area the Flutter child window returns HTTRANSPARENT for
//    WM_NCHITTEST, so hit testing falls through to the top-level window,
//    which returns HTMAXBUTTON → the system shows the snap picker;
// 3. Mouse messages in that area become non-client messages that Flutter
//    never receives, so this code reports the hover / pressed state
//    (maximizeButtonState) and clicks (maximizeButtonClick) back to Dart for
//    drawing and handling.
class SnapLayout {
 public:
  SnapLayout(HWND top_level, HWND flutter_view, flutter::BinaryMessenger* messenger);
  ~SnapLayout();

  SnapLayout(const SnapLayout&) = delete;
  SnapLayout& operator=(const SnapLayout&) = delete;

  // Top-level window messages; returns a result when the message must be
  // intercepted.
  std::optional<LRESULT> HandleTopLevel(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam);

 private:
  static LRESULT CALLBACK ViewProc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam);

  // Whether a screen coordinate falls on the maximize button.
  bool HitTest(POINT screen) const;
  void SetState(bool hovered, bool pressed);

  HWND top_level_;
  HWND view_;
  WNDPROC view_proc_ = nullptr;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  // Position of the maximize button in the Flutter view (logical pixels).
  bool has_button_ = false;
  double left_ = 0, top_ = 0, width_ = 0, height_ = 0;

  bool hovered_ = false;
  bool pressed_ = false;
};

#endif  // RUNNER_SNAP_LAYOUT_H_
