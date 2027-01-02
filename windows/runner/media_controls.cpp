#include "media_controls.h"

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

// The C++/WinRT headers produce warnings unrelated to this project under
// /W4 /WX, so their warning level is lowered separately
#pragma warning(push, 0)
#include <systemmediatransportcontrolsinterop.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Media.h>
#include <winrt/Windows.Storage.Streams.h>
#pragma warning(pop)

#include <algorithm>
#include <chrono>
#include <optional>
#include <string>

#include "taskbar_thumbnail.h"

namespace {

using flutter::EncodableMap;
using flutter::EncodableValue;
using winrt::Windows::Media::MediaPlaybackStatus;
using winrt::Windows::Media::MediaPlaybackType;
using winrt::Windows::Media::PlaybackPositionChangeRequestedEventArgs;
using winrt::Windows::Media::SystemMediaTransportControls;
using winrt::Windows::Media::SystemMediaTransportControlsButton;
using winrt::Windows::Media::SystemMediaTransportControlsButtonPressedEventArgs;
using winrt::Windows::Media::SystemMediaTransportControlsTimelineProperties;

// Private messages this class posts to the window (WM_APP range, avoiding
// values commonly used by Flutter / plugins).
constexpr UINT kButtonMessage = WM_APP + 0x51;
constexpr UINT kSeekMessage = WM_APP + 0x52;

std::string GetString(const EncodableMap& map, const char* key) {
  auto it = map.find(EncodableValue(key));
  if (it == map.end()) return {};
  if (auto value = std::get_if<std::string>(&it->second)) return *value;
  return {};
}

bool GetBool(const EncodableMap& map, const char* key) {
  auto it = map.find(EncodableValue(key));
  if (it == map.end()) return false;
  if (auto value = std::get_if<bool>(&it->second)) return *value;
  return false;
}

int64_t GetInt(const EncodableMap& map, const char* key) {
  auto it = map.find(EncodableValue(key));
  if (it == map.end()) return 0;
  if (auto value = std::get_if<int32_t>(&it->second)) return *value;
  if (auto value = std::get_if<int64_t>(&it->second)) return *value;
  return 0;
}

winrt::Windows::Foundation::TimeSpan Millis(int64_t ms) {
  return std::chrono::duration_cast<winrt::Windows::Foundation::TimeSpan>(std::chrono::milliseconds(ms));
}

const char* ButtonName(SystemMediaTransportControlsButton button) {
  switch (button) {
    case SystemMediaTransportControlsButton::Play:
      return "play";
    case SystemMediaTransportControlsButton::Pause:
      return "pause";
    case SystemMediaTransportControlsButton::Stop:
      return "stop";
    case SystemMediaTransportControlsButton::Next:
      return "next";
    case SystemMediaTransportControlsButton::Previous:
      return "previous";
    default:
      return nullptr;
  }
}

}  // namespace

struct MediaControls::Impl {
  HWND window;
  std::unique_ptr<flutter::MethodChannel<EncodableValue>> channel;
  SystemMediaTransportControls smtc{nullptr};
  winrt::event_token button_token{};
  winrt::event_token seek_token{};
  int64_t duration_ms = 0;
  std::unique_ptr<TaskbarThumbnail> thumbnail;

  Impl(HWND hwnd, flutter::BinaryMessenger* messenger) : window(hwnd) {
    channel = std::make_unique<flutter::MethodChannel<EncodableValue>>(
        messenger, "flutify/media_controls", &flutter::StandardMethodCodec::GetInstance());
    channel->SetMethodCallHandler([this](const auto& call, auto result) { OnMethodCall(call, std::move(result)); });
    thumbnail = std::make_unique<TaskbarThumbnail>(window, [this](const char* name) {
      channel->InvokeMethod("button", std::make_unique<EncodableValue>(std::string(name)));
    });

    try {
      // Desktop (Win32) apps must get SMTC per window through Interop
      auto interop = winrt::get_activation_factory<SystemMediaTransportControls, ISystemMediaTransportControlsInterop>();
      winrt::check_hresult(interop->GetForWindow(window, winrt::guid_of<SystemMediaTransportControls>(),
                                                 winrt::put_abi(smtc)));
      smtc.IsPlayEnabled(true);
      smtc.IsPauseEnabled(true);
      smtc.IsStopEnabled(true);
      smtc.IsNextEnabled(true);
      smtc.IsPreviousEnabled(true);
      smtc.IsEnabled(false);  // show the media card only once there is a track
      smtc.DisplayUpdater().Type(MediaPlaybackType::Music);

      HWND target = window;
      button_token = smtc.ButtonPressed(
          [target](const SystemMediaTransportControls&, const SystemMediaTransportControlsButtonPressedEventArgs& args) {
            PostMessage(target, kButtonMessage, static_cast<WPARAM>(args.Button()), 0);
          });
      seek_token = smtc.PlaybackPositionChangeRequested(
          [target](const SystemMediaTransportControls&, const PlaybackPositionChangeRequestedEventArgs& args) {
            auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(args.RequestedPlaybackPosition()).count();
            PostMessage(target, kSeekMessage, 0, static_cast<LPARAM>(ms));
          });
    } catch (...) {
      smtc = nullptr;  // Not supported by the system (e.g. stripped-down Windows): Dart calls still return as usual, they just have no effect
    }
  }

  ~Impl() {
    if (smtc) {
      try {
        smtc.ButtonPressed(button_token);
        smtc.PlaybackPositionChangeRequested(seek_token);
        smtc.IsEnabled(false);
      } catch (...) {
      }
    }
    thumbnail.reset();
    channel->SetMethodCallHandler(nullptr);
  }

  void OnMethodCall(const flutter::MethodCall<EncodableValue>& call,
                    std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
    const auto* args = std::get_if<EncodableMap>(call.arguments());
    // The taskbar thumbnail does not depend on SMTC being available.
    if (call.method_name() == "setTrack") {
      thumbnail->SetTrack(args != nullptr, args ? GetInt(*args, "durationMs") : 0);
    } else if (call.method_name() == "setPlayback" && args) {
      thumbnail->SetPlayback(GetBool(*args, "playing"), GetBool(*args, "buffering"), GetInt(*args, "positionMs"),
                             GetBool(*args, "canPrevious"), GetBool(*args, "canNext"));
    }
    if (!smtc) {
      result->Success();
      return;
    }
    try {
      if (call.method_name() == "setTrack") {
        SetTrack(args);
      } else if (call.method_name() == "setPlayback") {
        if (args) SetPlayback(*args);
      } else {
        result->NotImplemented();
        return;
      }
      result->Success();
    } catch (const winrt::hresult_error& e) {
      result->Error("smtc", winrt::to_string(e.message()));
    } catch (...) {
      result->Error("smtc", "unknown error");
    }
  }

  void SetTrack(const EncodableMap* args) {
    auto updater = smtc.DisplayUpdater();
    if (!args) {
      updater.ClearAll();
      updater.Update();
      smtc.PlaybackStatus(MediaPlaybackStatus::Closed);
      smtc.IsEnabled(false);
      duration_ms = 0;
      return;
    }
    updater.Type(MediaPlaybackType::Music);
    auto music = updater.MusicProperties();
    music.Title(winrt::to_hstring(GetString(*args, "title")));
    music.Artist(winrt::to_hstring(GetString(*args, "artist")));
    music.AlbumTitle(winrt::to_hstring(GetString(*args, "album")));
    const auto art = GetString(*args, "artUrl");
    if (art.empty()) {
      updater.Thumbnail(nullptr);
    } else {
      updater.Thumbnail(winrt::Windows::Storage::Streams::RandomAccessStreamReference::CreateFromUri(
          winrt::Windows::Foundation::Uri(winrt::to_hstring(art))));
    }
    updater.Update();
    duration_ms = GetInt(*args, "durationMs");
    smtc.IsEnabled(true);
  }

  void SetPlayback(const EncodableMap& args) {
    const bool playing = GetBool(args, "playing");
    smtc.PlaybackStatus(playing ? MediaPlaybackStatus::Playing : MediaPlaybackStatus::Paused);
    smtc.IsNextEnabled(GetBool(args, "canNext"));
    smtc.IsPreviousEnabled(GetBool(args, "canPrevious"));
    // While the length is unknown an empty timeline replaces the previous
    // track's, or its progress would stay on the card
    const int64_t length = std::max<int64_t>(duration_ms, 0);
    SystemMediaTransportControlsTimelineProperties timeline;
    timeline.StartTime(Millis(0));
    timeline.MinSeekTime(Millis(0));
    timeline.EndTime(Millis(length));
    timeline.MaxSeekTime(Millis(length));
    timeline.Position(Millis(std::min(GetInt(args, "positionMs"), length)));
    smtc.UpdateTimelineProperties(timeline);
  }
};

MediaControls::MediaControls(HWND window, flutter::BinaryMessenger* messenger)
    : impl_(std::make_unique<Impl>(window, messenger)) {}

MediaControls::~MediaControls() = default;

bool MediaControls::HandleMessage(UINT message, WPARAM wparam, LPARAM lparam) {
  if (impl_->thumbnail->HandleMessage(message, wparam, lparam)) return true;
  if (message == kButtonMessage) {
    const char* name = ButtonName(static_cast<SystemMediaTransportControlsButton>(wparam));
    if (name) impl_->channel->InvokeMethod("button", std::make_unique<EncodableValue>(std::string(name)));
    return true;
  }
  if (message == kSeekMessage) {
    impl_->channel->InvokeMethod("seek", std::make_unique<EncodableValue>(static_cast<int64_t>(lparam)));
    return true;
  }
  return false;
}
