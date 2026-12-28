#ifndef RUNNER_PROTOCOL_HANDLER_H_
#define RUNNER_PROTOCOL_HANDLER_H_

#include <flutter/binary_messenger.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <optional>
#include <vector>
#include <string>

/// `spotify:` links (launched from a browser / other programs) and single
/// instance.
///
/// - At startup, registers Flutify as an app that can handle `spotify:` (HKCU
///   Capabilities, listed in Windows "Default apps"); it takes over `spotify:`
///   directly only when the system has no usable handler, so it never steals
///   it from the official client. The user can set it as default / restore it
///   manually in settings (MethodChannel `flutify/protocol`).
/// - When an instance is already running, the link is forwarded to it via
///   WM_COPYDATA, its window is activated, and this process exits.
namespace protocol_handler {

/// Whether [link] is a playback command from the taskbar jump list
/// (`flutify:toggle` and the like) rather than something to open.
bool IsPlaybackCommand(const std::string& link);

/// The `spotify:` / `open.spotify.com` link or playback command on the command
/// line (empty if none).
std::string FindLinkArgument(const std::vector<std::string>& args);

/// An instance is already running: forward [link] (may be empty, just
/// activates the window) and return true; the caller should exit right away.
/// Returns false when there is no window to forward to, so startup continues
/// as usual.
bool ForwardToRunningInstance(const std::string& link);

/// Registers the handler (idempotent, called at every startup; points at the
/// current exe path, so it updates itself if the install directory moves).
void RegisterHandler();

/// Marks the main window so a second instance can find it.
void MarkMainWindow(HWND hwnd);

/// If a WM_COPYDATA received by the main window is a forwarded link, returns
/// its content (possibly an empty string).
std::optional<std::string> ReadForwardedLink(UINT message, LPARAM lparam);

/// Restores the window and brings it to the foreground.
void ActivateWindow(HWND hwnd);

/// `flutify/protocol`:
/// - `initialLink` → the link from the launch arguments (returned only once);
/// - `status` → {isDefault, otherHandler};
/// - `setDefault(bool)` → set as default (backing up the original handler) /
///   restore the original handler.
/// When the native side receives a forwarded link it calls Dart's
/// `openLink(String)`.
class ProtocolChannel {
 public:
  ProtocolChannel(flutter::BinaryMessenger* messenger, std::string initial_link);
  void DeliverLink(const std::string& link);

 private:
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::string initial_link_;
  // Ready only once the Dart side has fetched initialLink; links forwarded
  // before that are held so they are not lost during startup
  bool dart_ready_ = false;
};

}  // namespace protocol_handler

#endif
