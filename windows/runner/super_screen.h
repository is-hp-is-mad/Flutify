#ifndef RUNNER_SUPER_SCREEN_H_
#define RUNNER_SUPER_SCREEN_H_

#include <flutter/binary_messenger.h>
#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <map>
#include <memory>
#include <string>
#include <vector>

class SuperScreenWindow;

// Super lyrics on other monitors (channel `flutify/super_screen`).
//
// Each monitor the user turns on gets a borderless window with a Flutter
// engine of its own, running the same program with an argument that makes it
// draw only the lyrics. That engine has none of the app's plugins; the
// messages from the app are passed on without looking into them.
class SuperScreen {
 public:
  SuperScreen(HWND main_window, const flutter::DartProject& project,
              flutter::BinaryMessenger* messenger);
  ~SuperScreen();

  SuperScreen(const SuperScreen&) = delete;
  SuperScreen& operator=(const SuperScreen&) = delete;

  // Called with every message of the main window; watches for monitors being
  // plugged in or removed.
  void HandleMessage(UINT message);

 private:
  using Value = flutter::EncodableValue;

  void HandleCall(const flutter::MethodCall<Value>& call,
                  std::unique_ptr<flutter::MethodResult<Value>> result);
  bool Open(const std::string& id);
  void Close(const std::string& id);
  void OnDisplaysChanged();
  void Tell(const std::string& method, const std::string& argument);

  // Runs from the main window's message loop, so that a window is never
  // destroyed while one of its own messages is being handled.
  void CloseLater(const std::string& id);

  HWND main_window_;
  flutter::DartProject project_;
  std::unique_ptr<flutter::MethodChannel<Value>> channel_;
  std::map<std::string, std::unique_ptr<SuperScreenWindow>> windows_;
  std::vector<std::string> closing_;
};

#endif  // RUNNER_SUPER_SCREEN_H_
