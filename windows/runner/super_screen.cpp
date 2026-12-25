#include "super_screen.h"

#include <flutter/standard_method_codec.h>
#include <flutter_windows.h>

#include <algorithm>
#include <functional>
#include <optional>
#include <utility>
#include <vector>

#include "resource.h"
#include "utils.h"

namespace {

constexpr wchar_t kWindowClass[] = L"FLUTIFY_SUPER_SCREEN";
constexpr char kMirrorArgument[] = "--super-screen-mirror";

// Posted to the main window: destroy the windows in `closing_`.
constexpr UINT kCloseMessage = WM_APP + 0x53;

struct Monitor {
  HMONITOR handle;
  std::wstring device;
  std::string id;
  std::string name;
  RECT rect;
};

// The names monitors give themselves ("DELL U2720Q"), by GDI device name.
// EnumDisplayDevices only knows the driver's name, usually "Generic PnP
// Monitor".
std::map<std::wstring, std::wstring> MonitorNames() {
  std::map<std::wstring, std::wstring> names;
  UINT32 path_count = 0;
  UINT32 mode_count = 0;
  if (GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS, &path_count,
                                  &mode_count) != ERROR_SUCCESS) {
    return names;
  }
  std::vector<DISPLAYCONFIG_PATH_INFO> paths(path_count);
  std::vector<DISPLAYCONFIG_MODE_INFO> modes(mode_count);
  if (QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, &path_count, paths.data(),
                         &mode_count, modes.data(),
                         nullptr) != ERROR_SUCCESS) {
    return names;
  }
  paths.resize(path_count);
  for (const auto& path : paths) {
    DISPLAYCONFIG_SOURCE_DEVICE_NAME source{};
    source.header.type = DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME;
    source.header.size = sizeof(source);
    source.header.adapterId = path.sourceInfo.adapterId;
    source.header.id = path.sourceInfo.id;
    DISPLAYCONFIG_TARGET_DEVICE_NAME target{};
    target.header.type = DISPLAYCONFIG_DEVICE_INFO_GET_TARGET_NAME;
    target.header.size = sizeof(target);
    target.header.adapterId = path.targetInfo.adapterId;
    target.header.id = path.targetInfo.id;
    if (DisplayConfigGetDeviceInfo(&source.header) == ERROR_SUCCESS &&
        DisplayConfigGetDeviceInfo(&target.header) == ERROR_SUCCESS &&
        target.monitorFriendlyDeviceName[0] != L'\0') {
      names[source.viewGdiDeviceName] = target.monitorFriendlyDeviceName;
    }
  }
  return names;
}

BOOL CALLBACK AddMonitor(HMONITOR handle, HDC, LPRECT, LPARAM param) {
  MONITORINFOEXW info{};
  info.cbSize = sizeof(info);
  if (!GetMonitorInfoW(handle, &info)) return TRUE;
  Monitor monitor{handle, info.szDevice, {}, {}, info.rcMonitor};
  // The device interface name stays the same for one monitor on one port;
  // `\\.\DISPLAY2` can move to another monitor after a restart.
  DISPLAY_DEVICEW device{};
  device.cb = sizeof(device);
  if (EnumDisplayDevicesW(info.szDevice, 0, &device,
                          EDD_GET_DEVICE_INTERFACE_NAME)) {
    monitor.id = Utf8FromUtf16(device.DeviceID);
    DISPLAY_DEVICEW friendly{};
    friendly.cb = sizeof(friendly);
    if (EnumDisplayDevicesW(info.szDevice, 0, &friendly, 0)) {
      monitor.name = Utf8FromUtf16(friendly.DeviceString);
    }
  }
  if (monitor.id.empty()) monitor.id = Utf8FromUtf16(info.szDevice);
  reinterpret_cast<std::vector<Monitor>*>(param)->push_back(std::move(monitor));
  return TRUE;
}

std::vector<Monitor> Monitors() {
  std::vector<Monitor> monitors;
  EnumDisplayMonitors(nullptr, nullptr, AddMonitor,
                      reinterpret_cast<LPARAM>(&monitors));
  if (GetEnvironmentVariableW(L"ZZ_SPLIT", nullptr, 0) != 0) {  // ZZTEMP
    Monitor right = monitors[0];
    right.id = "zz-right";
    right.name = "ZZ";
    right.handle = nullptr;
    const LONG middle = (right.rect.left + right.rect.right) / 2;
    monitors[0].rect.right = middle;
    right.rect.left = middle;
    monitors.push_back(right);
    return monitors;
  }
  const auto names = MonitorNames();
  for (Monitor& monitor : monitors) {
    const auto name = names.find(monitor.device);
    if (name != names.end()) {
      monitor.name = Utf8FromUtf16(name->second.c_str());
    }
  }
  return monitors;
}

}  // namespace

// One borderless window that fills a monitor.
class SuperScreenWindow {
 public:
  using Call = std::function<void(const std::string& method,
                                  const std::string& argument)>;

  SuperScreenWindow(const RECT& rect, const flutter::DartProject& project,
                    std::function<void()> on_close, Call on_call)
      : on_close_(std::move(on_close)) {
    HINSTANCE instance = GetModuleHandle(nullptr);
    static const ATOM window_class = [instance] {
      WNDCLASSW wc{};
      wc.lpszClassName = kWindowClass;
      wc.hInstance = instance;
      wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
      wc.hIcon = LoadIcon(instance, MAKEINTRESOURCE(IDI_APP_ICON));
      wc.hbrBackground = static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH));
      wc.lpfnWndProc = WndProc;
      return RegisterClassW(&wc);
    }();
    if (window_class == 0) return;
    const int width = rect.right - rect.left;
    const int height = rect.bottom - rect.top;
    window_ = CreateWindowExW(WS_EX_TOOLWINDOW, kWindowClass, L"Flutify",
                              WS_POPUP | WS_CLIPCHILDREN, rect.left, rect.top,
                              width, height, nullptr, nullptr, instance, this);
    if (window_ == nullptr) return;

    controller_ = std::make_unique<flutter::FlutterViewController>(
        width, height, project);
    if (!controller_->engine() || !controller_->view()) {
      controller_ = nullptr;
      return;
    }
    channel_ =
        std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
            controller_->engine()->messenger(), "flutify/super_screen_mirror",
            &flutter::StandardMethodCodec::GetInstance());
    channel_->SetMethodCallHandler(
        [on_call = std::move(on_call)](const auto& call, auto result) {
          const auto* argument = std::get_if<std::string>(call.arguments());
          result->Success();
          on_call(call.method_name(), argument ? *argument : std::string());
        });
    child_ = controller_->view()->GetNativeWindow();
    SetParent(child_, window_);
    MoveWindow(child_, 0, 0, width, height, TRUE);
    // The main window keeps the keyboard until this one is clicked.
    SetWindowPos(window_, HWND_TOPMOST, rect.left, rect.top, width, height,
                 SWP_NOACTIVATE | SWP_SHOWWINDOW);
  }

  ~SuperScreenWindow() {
    // Released before the engine it belongs to.
    channel_ = nullptr;
    controller_ = nullptr;
    if (window_ != nullptr) {
      SetWindowLongPtrW(window_, GWLP_USERDATA, 0);
      DestroyWindow(window_);
    }
  }

  SuperScreenWindow(const SuperScreenWindow&) = delete;
  SuperScreenWindow& operator=(const SuperScreenWindow&) = delete;

  bool valid() const { return controller_ != nullptr; }

  void MoveTo(const RECT& rect) {
    SetWindowPos(window_, nullptr, rect.left, rect.top, rect.right - rect.left,
                 rect.bottom - rect.top, SWP_NOACTIVATE | SWP_NOZORDER);
  }

  void Send(const flutter::EncodableValue& message) {
    channel_->InvokeMethod("message",
                           std::make_unique<flutter::EncodableValue>(message));
  }

 private:
  static LRESULT CALLBACK WndProc(HWND window, UINT message, WPARAM wparam,
                                  LPARAM lparam) noexcept {
    if (message == WM_NCCREATE) {
      auto* create = reinterpret_cast<CREATESTRUCTW*>(lparam);
      SetWindowLongPtrW(window, GWLP_USERDATA,
                        reinterpret_cast<LONG_PTR>(create->lpCreateParams));
    }
    auto* self = reinterpret_cast<SuperScreenWindow*>(
        GetWindowLongPtrW(window, GWLP_USERDATA));
    return self ? self->Handle(window, message, wparam, lparam)
                : DefWindowProcW(window, message, wparam, lparam);
  }

  LRESULT Handle(HWND window, UINT message, WPARAM wparam, LPARAM lparam) {
    if (controller_) {
      if (auto result = controller_->HandleTopLevelWindowProc(window, message,
                                                              wparam, lparam)) {
        return *result;
      }
    }
    switch (message) {
      case WM_SIZE:
        if (child_ != nullptr) {
          MoveWindow(child_, 0, 0, LOWORD(lparam), HIWORD(lparam), TRUE);
        }
        return 0;
      case WM_ACTIVATE:
        if (LOWORD(wparam) != WA_INACTIVE && child_ != nullptr) {
          SetFocus(child_);
        }
        return 0;
      case WM_DPICHANGED:
        // The window always fills its monitor; see MoveTo.
        return 0;
      case WM_FONTCHANGE:
        if (controller_) controller_->engine()->ReloadSystemFonts();
        return 0;
      case WM_CLOSE:
        // Alt+F4.
        on_close_();
        return 0;
    }
    return DefWindowProcW(window, message, wparam, lparam);
  }

  std::function<void()> on_close_;
  HWND window_ = nullptr;
  HWND child_ = nullptr;
  std::unique_ptr<flutter::FlutterViewController> controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

SuperScreen::SuperScreen(HWND main_window, const flutter::DartProject& project,
                         flutter::BinaryMessenger* messenger)
    : main_window_(main_window), project_(project) {
  project_.set_dart_entrypoint_arguments({kMirrorArgument});
  channel_ = std::make_unique<flutter::MethodChannel<Value>>(
      messenger, "flutify/super_screen",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    HandleCall(call, std::move(result));
  });
}

SuperScreen::~SuperScreen() {
  windows_.clear();
  channel_ = nullptr;
}

void SuperScreen::HandleCall(
    const flutter::MethodCall<Value>& call,
    std::unique_ptr<flutter::MethodResult<Value>> result) {
  const auto* id = std::get_if<std::string>(call.arguments());
  if (call.method_name() == "displays") {
    const HMONITOR current =
        MonitorFromWindow(main_window_, MONITOR_DEFAULTTONEAREST);
    flutter::EncodableList displays;
    for (const Monitor& monitor : Monitors()) {
      displays.push_back(Value(flutter::EncodableMap{
          {Value("id"), Value(monitor.id)},
          {Value("name"), Value(monitor.name)},
          {Value("width"),
           Value(static_cast<int32_t>(monitor.rect.right - monitor.rect.left))},
          {Value("height"),
           Value(static_cast<int32_t>(monitor.rect.bottom - monitor.rect.top))},
          {Value("current"), Value(monitor.handle == current)},
      }));
    }
    result->Success(Value(std::move(displays)));
  } else if (call.method_name() == "open" && id != nullptr) {
    result->Success(Value(Open(*id)));
  } else if (call.method_name() == "close" && id != nullptr) {
    Close(*id);
    result->Success();
  } else if (call.method_name() == "send") {
    const auto* arguments =
        std::get_if<flutter::EncodableMap>(call.arguments());
    if (arguments != nullptr) {
      const auto target = arguments->find(Value("id"));
      const auto message = arguments->find(Value("message"));
      if (target != arguments->end() && message != arguments->end()) {
        if (const auto* key = std::get_if<std::string>(&target->second)) {
          const auto window = windows_.find(*key);
          if (window != windows_.end()) window->second->Send(message->second);
        }
      }
    }
    result->Success();
  } else {
    result->NotImplemented();
  }
}

bool SuperScreen::Open(const std::string& id) {
  if (windows_.count(id) != 0) return true;
  for (const Monitor& monitor : Monitors()) {
    if (monitor.id != id) continue;
    auto window = std::make_unique<SuperScreenWindow>(
        monitor.rect, project_, [this, id] { CloseLater(id); },
        [this, id](const std::string& method, const std::string& argument) {
          Tell(method, method == "command" ? argument : id);
        });
    if (!window->valid()) return false;
    windows_[id] = std::move(window);
    return true;
  }
  return false;
}

void SuperScreen::Close(const std::string& id) { windows_.erase(id); }

void SuperScreen::CloseLater(const std::string& id) {
  closing_.push_back(id);
  PostMessageW(main_window_, kCloseMessage, 0, 0);
}

void SuperScreen::HandleMessage(UINT message) {
  if (message == WM_DISPLAYCHANGE) {
    OnDisplaysChanged();
  } else if (message == kCloseMessage && !closing_.empty()) {
    const auto closing = std::exchange(closing_, {});
    for (const auto& id : closing) {
      if (windows_.erase(id) != 0) Tell("closed", id);
    }
  }
}

void SuperScreen::OnDisplaysChanged() {
  const auto monitors = Monitors();
  std::vector<std::string> gone;
  for (const auto& [id, window] : windows_) {
    const auto monitor =
        std::find_if(monitors.begin(), monitors.end(),
                     [&id = id](const Monitor& m) { return m.id == id; });
    if (monitor == monitors.end()) {
      gone.push_back(id);
    } else {
      // Another resolution or arrangement.
      window->MoveTo(monitor->rect);
    }
  }
  for (const auto& id : gone) {
    windows_.erase(id);
    Tell("closed", id);
  }
  Tell("displaysChanged", "");
}

void SuperScreen::Tell(const std::string& method, const std::string& argument) {
  channel_->InvokeMethod(method, std::make_unique<Value>(argument));
}
