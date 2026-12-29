#ifndef RUNNER_JUMP_LIST_H_
#define RUNNER_JUMP_LIST_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <string>
#include <vector>

// The menu shown by right-clicking the taskbar icon: playback commands and what
// was played last.
//
// Each entry starts Flutify with one argument, either a `flutify:` command or a
// `spotify:` link; a running instance receives it through protocol_handler.
// Channel `flutify/icon_menu` (Dart side:
// lib/services/platform_features/icon_menu.dart). `update` returns the entries
// that the user removed from the list, which must not be added again.
namespace jump_list {

struct Entry {
  std::string uri;
  std::wstring label;
};

// Writes the list for this app. With no entries at all it is deleted.
HRESULT Update(const std::vector<Entry>& commands,
               const std::vector<Entry>& recents,
               const std::wstring& recent_title,
               std::vector<std::string>* removed);

std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> CreateChannel(
    flutter::BinaryMessenger* messenger);

}  // namespace jump_list

#endif  // RUNNER_JUMP_LIST_H_
