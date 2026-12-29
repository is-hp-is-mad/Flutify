#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>
#include <string>

#include "audio_rhythm.h"
#include "jump_list.h"
#include "media_controls.h"
#include "motion_video_plugin.h"
#include "protocol_handler.h"
#include "snap_layout.h"
#include "super_screen.h"
#include "system_proxy_windows.h"
#include "taskbar_lyrics.h"
#include "win32_window.h"
#include "windows_trust_store.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

  // The `spotify:` link from the launch arguments; the Dart side picks it up via
  // `flutify/protocol` once ready.
  void SetInitialLink(std::string link) { initial_link_ = std::move(link); }

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // System media controls (SMTC).
  std::unique_ptr<MediaControls> media_controls_;

  // Windows 11 snap layouts: hit testing for the custom-drawn maximize button.
  std::unique_ptr<SnapLayout> snap_layout_;

  // Menu of the taskbar icon.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> jump_list_;

  // Taskbar lyrics (a lyrics window embedded in the Windows taskbar).
  std::unique_ptr<TaskbarLyrics> taskbar_lyrics_;
  std::unique_ptr<MotionVideoPlugin> motion_video_;
  // Super lyrics on other monitors.
  std::unique_ptr<SuperScreen> super_screen_;
  // Lyrics background rhythm (process loopback capture).
  std::unique_ptr<AudioRhythm> audio_rhythm_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> trust_store_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      system_proxy_;

  // `spotify:` links: from the launch arguments and forwarded from other
  // instances.
  std::unique_ptr<protocol_handler::ProtocolChannel> protocol_;
  std::string initial_link_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
