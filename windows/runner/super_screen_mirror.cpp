#include "super_screen_mirror.h"

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/standard_message_codec.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>

#include <cstdlib>
#include <memory>
#include <mutex>
#include <thread>
#include <utility>

#include "resource.h"
#include "super_screen_monitors.h"
#include "super_screen_pipe.h"
#include "utils.h"

namespace {

constexpr wchar_t kWindowClass[] = L"FLUTIFY_SUPER_SCREEN";

// What `main` looks for in Dart.
constexpr char kMirrorArgument[] = "--super-screen-mirror";

// Posted to the window: messages from the app are waiting.
constexpr UINT kMessagesWaiting = WM_APP + 1;

// Ends this process at once. Nothing here is worth saving, and shutting down
// an engine next to a running one is what this process exists to avoid.
[[noreturn]] void Quit(UINT code) {
  TerminateProcess(GetCurrentProcess(), code);
  std::abort();
}

std::optional<SuperScreenMonitor> FindMonitor(const std::string& id) {
  for (auto& monitor : SuperScreenMonitors()) {
    if (monitor.id == id) return std::move(monitor);
  }
  return std::nullopt;
}

// One borderless window that fills a monitor.
class MirrorWindow {
 public:
  MirrorWindow(std::string id, HANDLE from_app, HANDLE to_app)
      : id_(std::move(id)), from_app_(from_app), to_app_(to_app) {}

  MirrorWindow(const MirrorWindow&) = delete;
  MirrorWindow& operator=(const MirrorWindow&) = delete;

  bool Create() {
    const auto monitor = FindMonitor(id_);
    if (!monitor) return false;
    HINSTANCE instance = GetModuleHandle(nullptr);
    WNDCLASSW window_class{};
    window_class.lpszClassName = kWindowClass;
    window_class.hInstance = instance;
    window_class.hCursor = LoadCursor(nullptr, IDC_ARROW);
    window_class.hIcon = LoadIcon(instance, MAKEINTRESOURCE(IDI_APP_ICON));
    window_class.hbrBackground =
        static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH));
    window_class.lpfnWndProc = WndProc;
    if (RegisterClassW(&window_class) == 0) return false;
    const RECT& rect = monitor->rect;
    const int width = rect.right - rect.left;
    const int height = rect.bottom - rect.top;
    window_ = CreateWindowExW(WS_EX_TOOLWINDOW, kWindowClass, L"Flutify",
                              WS_POPUP | WS_CLIPCHILDREN, rect.left, rect.top,
                              width, height, nullptr, nullptr, instance, this);
    if (window_ == nullptr) return false;

    flutter::DartProject project(L"data");
    project.set_dart_entrypoint_arguments({kMirrorArgument});
    controller_ = std::make_unique<flutter::FlutterViewController>(
        width, height, project);
    if (!controller_->engine() || !controller_->view()) return false;
    channel_ =
        std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
            controller_->engine()->messenger(), "flutify/super_screen_mirror",
            &flutter::StandardMethodCodec::GetInstance());
    channel_->SetMethodCallHandler([this](const auto& call, auto result) {
      const auto* argument = std::get_if<std::string>(call.arguments());
      std::string line = call.method_name() + "\n";
      if (argument != nullptr) line += *argument;
      WriteSuperScreenFrame(to_app_, {line.begin(), line.end()});
      result->Success();
    });
    child_ = controller_->view()->GetNativeWindow();
    SetParent(child_, window_);
    MoveWindow(child_, 0, 0, width, height, TRUE);
    std::thread([this] { ReadMessages(); }).detach();
    // The app keeps the keyboard until this window is clicked.
    SetWindowPos(window_, HWND_TOPMOST, rect.left, rect.top, width, height,
                 SWP_NOACTIVATE | SWP_SHOWWINDOW);
    return true;
  }

 private:
  static LRESULT CALLBACK WndProc(HWND window, UINT message, WPARAM wparam,
                                  LPARAM lparam) noexcept {
    if (message == WM_NCCREATE) {
      auto* create = reinterpret_cast<CREATESTRUCTW*>(lparam);
      SetWindowLongPtrW(window, GWLP_USERDATA,
                        reinterpret_cast<LONG_PTR>(create->lpCreateParams));
    }
    auto* self = reinterpret_cast<MirrorWindow*>(
        GetWindowLongPtrW(window, GWLP_USERDATA));
    return self ? self->Handle(window, message, wparam, lparam)
                : DefWindowProcW(window, message, wparam, lparam);
  }

  LRESULT Handle(HWND window, UINT message, WPARAM wparam, LPARAM lparam) {
    // Alt+F4. Not left to Flutter, which would ask Dart and shut down.
    if (message == WM_CLOSE) Quit(0);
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
        // The window always fills its monitor; see WM_DISPLAYCHANGE.
        return 0;
      case WM_DISPLAYCHANGE: {
        const auto monitor = FindMonitor(id_);
        // Unplugged.
        if (!monitor) Quit(0);
        // Another resolution or arrangement.
        const RECT& rect = monitor->rect;
        SetWindowPos(window, nullptr, rect.left, rect.top,
                     rect.right - rect.left, rect.bottom - rect.top,
                     SWP_NOACTIVATE | SWP_NOZORDER);
        return 0;
      }
      case WM_FONTCHANGE:
        if (controller_) controller_->engine()->ReloadSystemFonts();
        return 0;
      case kMessagesWaiting:
        Deliver();
        return 0;
    }
    return DefWindowProcW(window, message, wparam, lparam);
  }

  void ReadMessages() {
    std::vector<uint8_t> bytes;
    while (ReadSuperScreenFrame(from_app_, &bytes)) {
      {
        std::lock_guard<std::mutex> lock(mutex_);
        waiting_.push_back(std::move(bytes));
      }
      bytes = {};
      PostMessageW(window_, kMessagesWaiting, 0, 0);
    }
    // The app is gone.
    Quit(0);
  }

  void Deliver() {
    std::vector<std::vector<uint8_t>> messages;
    {
      std::lock_guard<std::mutex> lock(mutex_);
      messages.swap(waiting_);
    }
    for (const auto& bytes : messages) {
      channel_->InvokeMethod(
          "message",
          flutter::StandardMessageCodec::GetInstance().DecodeMessage(bytes));
    }
  }

  const std::string id_;
  const HANDLE from_app_;
  const HANDLE to_app_;
  HWND window_ = nullptr;
  HWND child_ = nullptr;
  std::unique_ptr<flutter::FlutterViewController> controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::mutex mutex_;
  std::vector<std::vector<uint8_t>> waiting_;
};

std::optional<std::string> ValueOf(const std::vector<std::string>& arguments,
                                   const wchar_t* name) {
  const std::string prefix = Utf8FromUtf16(name);
  for (const auto& argument : arguments) {
    if (argument.compare(0, prefix.size(), prefix) == 0) {
      return argument.substr(prefix.size());
    }
  }
  return std::nullopt;
}

HANDLE HandleOf(const std::string& number) {
  return reinterpret_cast<HANDLE>(
      static_cast<uintptr_t>(std::strtoull(number.c_str(), nullptr, 10)));
}

}  // namespace

std::optional<int> RunSuperScreenMirror(
    const std::vector<std::string>& arguments) {
  const auto id = ValueOf(arguments, kSuperScreenMirrorSwitch);
  if (!id) return std::nullopt;
  const auto pipes = ValueOf(arguments, kSuperScreenPipesSwitch);
  const size_t comma = pipes ? pipes->find(',') : std::string::npos;
  if (comma == std::string::npos) return EXIT_FAILURE;
  MirrorWindow window(*id, HandleOf(pipes->substr(0, comma)),
                      HandleOf(pipes->substr(comma + 1)));
  if (!window.Create()) Quit(EXIT_FAILURE);
  MSG message;
  while (GetMessageW(&message, nullptr, 0, 0)) {
    TranslateMessage(&message);
    DispatchMessageW(&message);
  }
  Quit(0);
}
