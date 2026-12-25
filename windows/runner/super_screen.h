#ifndef RUNNER_SUPER_SCREEN_H_
#define RUNNER_SUPER_SCREEN_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <map>
#include <memory>
#include <string>

// Super lyrics on other monitors (channel `flutify/super_screen`).
//
// Each monitor the user turns on gets a process of its own: the same program,
// started with an argument that makes it draw only the lyrics in a borderless
// window (see super_screen_mirror.h). The messages from the app are passed on
// without looking into them.
//
// A process rather than a second Flutter engine in this one: engines in one
// process share the state of the graphics driver, and closing one while the
// other draws can end the whole app. A process is simply ended, and whatever
// goes wrong in it stays there.
class SuperScreen {
 public:
  SuperScreen(HWND main_window, flutter::BinaryMessenger* messenger);
  ~SuperScreen();

  SuperScreen(const SuperScreen&) = delete;
  SuperScreen& operator=(const SuperScreen&) = delete;

  // Called with every message of the main window; watches for monitors being
  // plugged in, removed or put to sleep.
  void HandleMessage(UINT message, WPARAM wparam, LPARAM lparam);

 private:
  using Value = flutter::EncodableValue;

  // The connection to the process on one monitor.
  struct Link;
  // What those processes said, waiting for the main window's thread.
  struct Inbox;

  void HandleCall(const flutter::MethodCall<Value>& call,
                  std::unique_ptr<flutter::MethodResult<Value>> result);
  // Answers [result] once the lyrics are there, or can't be.
  void Open(const std::string& id,
            std::unique_ptr<flutter::MethodResult<Value>> result);
  void Send(const std::string& id, const Value& message);
  void Close(const std::string& id);
  void ReadInbox();
  void Tell(const std::string& method, const std::string& argument);

  static void ReadFrom(std::shared_ptr<Link> link,
                       std::shared_ptr<Inbox> inbox);
  static void WriteTo(std::shared_ptr<Link> link);

  HWND main_window_;
  // Ends the other processes together with this one, however it ends.
  HANDLE job_ = nullptr;
  HPOWERNOTIFY power_ = nullptr;
  bool asleep_ = false;
  std::unique_ptr<flutter::MethodChannel<Value>> channel_;
  std::map<std::string, std::shared_ptr<Link>> links_;
  std::shared_ptr<Inbox> inbox_;
};

#endif  // RUNNER_SUPER_SCREEN_H_
