#include "super_screen.h"

#include <flutter/standard_message_codec.h>
#include <flutter/standard_method_codec.h>

#include <condition_variable>
#include <deque>
#include <mutex>
#include <thread>
#include <utility>
#include <vector>

#include "super_screen_mirror.h"
#include "super_screen_monitors.h"
#include "super_screen_pipe.h"

namespace {

// Posted to the main window: `Inbox` is not empty.
constexpr UINT kInboxMessage = WM_APP + 0x53;

// GUID_CONSOLE_DISPLAY_STATE, which the SDK only declares.
constexpr GUID kDisplayState = {
    0x6fe69556,
    0x704a,
    0x47a0,
    {0x8f, 0x24, 0xc2, 0x8d, 0x93, 0x6f, 0xda, 0x47}};

// Two handles for a pipe that only the other process's end can inherit.
bool CreatePipeFor(HANDLE* ours, HANDLE* theirs, bool they_read) {
  SECURITY_ATTRIBUTES inherit{sizeof(inherit), nullptr, TRUE};
  HANDLE read = nullptr;
  HANDLE write = nullptr;
  if (!CreatePipe(&read, &write, &inherit, 1 << 16)) return false;
  *ours = they_read ? write : read;
  *theirs = they_read ? read : write;
  SetHandleInformation(*ours, HANDLE_FLAG_INHERIT, 0);
  return true;
}

std::wstring ProgramPath() {
  std::wstring path(MAX_PATH, L'\0');
  while (true) {
    const DWORD length = GetModuleFileNameW(nullptr, path.data(),
                                            static_cast<DWORD>(path.size()));
    if (length < path.size()) {
      path.resize(length);
      return path;
    }
    path.resize(path.size() * 2);
  }
}

// Starts this program for [monitor]. It inherits only the two pipe ends.
HANDLE StartMirror(const SuperScreenMonitor& monitor, HANDLE read, HANDLE write,
                   HANDLE job) {
  const std::wstring program = ProgramPath();
  std::wstring command =
      L"\"" + program + L"\" \"" + kSuperScreenMirrorSwitch + monitor.key +
      L"\" " + kSuperScreenPipesSwitch +
      std::to_wstring(reinterpret_cast<uintptr_t>(read)) + L"," +
      std::to_wstring(reinterpret_cast<uintptr_t>(write));

  SIZE_T size = 0;
  InitializeProcThreadAttributeList(nullptr, 1, 0, &size);
  std::vector<char> storage(size);
  auto* attributes =
      reinterpret_cast<LPPROC_THREAD_ATTRIBUTE_LIST>(storage.data());
  if (!InitializeProcThreadAttributeList(attributes, 1, 0, &size)) {
    return nullptr;
  }
  HANDLE inherited[] = {read, write};
  STARTUPINFOEXW startup{};
  startup.StartupInfo.cb = sizeof(startup);
  startup.lpAttributeList = attributes;
  PROCESS_INFORMATION process{};
  const bool started =
      UpdateProcThreadAttribute(attributes, 0,
                                PROC_THREAD_ATTRIBUTE_HANDLE_LIST, inherited,
                                sizeof(inherited), nullptr, nullptr) &&
      CreateProcessW(program.c_str(), command.data(), nullptr, nullptr, TRUE,
                     CREATE_SUSPENDED | EXTENDED_STARTUPINFO_PRESENT, nullptr,
                     nullptr, &startup.StartupInfo, &process);
  DeleteProcThreadAttributeList(attributes);
  if (!started) return nullptr;
  if (job != nullptr) AssignProcessToJobObject(job, process.hProcess);
  ResumeThread(process.hThread);
  CloseHandle(process.hThread);
  return process.hProcess;
}

}  // namespace

// Shared by the main window and the two threads that wait on the pipes, so
// that nobody has to wait for them.
struct SuperScreen::Link {
  std::string id;
  HANDLE process = nullptr;
  HANDLE read = nullptr;
  HANDLE write = nullptr;

  std::mutex mutex;
  std::condition_variable changed;
  std::deque<std::vector<uint8_t>> queue;
  bool stopped = false;

  // Only for the main window's thread: the call that started this, until it
  // is answered.
  std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> opening;

  void Answer(bool opened) {
    if (!opening) return;
    std::exchange(opening, nullptr)->Success(flutter::EncodableValue(opened));
  }

  ~Link() {
    for (HANDLE handle : {process, read, write}) {
      if (handle != nullptr) CloseHandle(handle);
    }
  }

  // Both threads end by themselves once the process is gone.
  void Stop() {
    TerminateProcess(process, 0);
    {
      std::lock_guard<std::mutex> lock(mutex);
      stopped = true;
    }
    changed.notify_all();
  }
};

struct SuperScreen::Inbox {
  struct Entry {
    std::shared_ptr<Link> link;
    // "closed" when the process is gone.
    std::string method;
    std::string argument;
  };

  explicit Inbox(HWND window) : window(window) {}

  void Add(Entry entry) {
    {
      std::lock_guard<std::mutex> lock(mutex);
      entries.push_back(std::move(entry));
    }
    PostMessageW(window, kInboxMessage, 0, 0);
  }

  const HWND window;
  std::mutex mutex;
  std::vector<Entry> entries;
};

SuperScreen::SuperScreen(HWND main_window, flutter::BinaryMessenger* messenger)
    : main_window_(main_window), inbox_(std::make_shared<Inbox>(main_window)) {
  job_ = CreateJobObjectW(nullptr, nullptr);
  if (job_ != nullptr) {
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
    limits.BasicLimitInformation.LimitFlags =
        JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    SetInformationJobObject(job_, JobObjectExtendedLimitInformation, &limits,
                            sizeof(limits));
  }
  power_ = RegisterPowerSettingNotification(main_window_, &kDisplayState,
                                            DEVICE_NOTIFY_WINDOW_HANDLE);
  channel_ = std::make_unique<flutter::MethodChannel<Value>>(
      messenger, "flutify/super_screen",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    HandleCall(call, std::move(result));
  });
}

SuperScreen::~SuperScreen() {
  if (power_ != nullptr) UnregisterPowerSettingNotification(power_);
  for (const auto& [id, link] : links_) {
    link->Answer(false);
    link->Stop();
  }
  if (job_ != nullptr) CloseHandle(job_);
}

void SuperScreen::HandleCall(
    const flutter::MethodCall<Value>& call,
    std::unique_ptr<flutter::MethodResult<Value>> result) {
  const auto* id = std::get_if<std::string>(call.arguments());
  if (call.method_name() == "displays") {
    const HMONITOR current =
        MonitorFromWindow(main_window_, MONITOR_DEFAULTTONEAREST);
    flutter::EncodableList displays;
    for (const auto& monitor : SuperScreenMonitors()) {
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
    Open(*id, std::move(result));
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
          Send(*key, message->second);
        }
      }
    }
    result->Success();
  } else {
    result->NotImplemented();
  }
}

void SuperScreen::Open(const std::string& id,
                       std::unique_ptr<flutter::MethodResult<Value>> result) {
  if (links_.count(id) != 0) {
    result->Success(Value(true));
    return;
  }
  for (const auto& monitor : SuperScreenMonitors()) {
    if (monitor.id != id) continue;
    auto link = std::make_shared<Link>();
    link->id = id;
    HANDLE read = nullptr;
    HANDLE write = nullptr;
    if (CreatePipeFor(&link->write, &read, true) &&
        CreatePipeFor(&link->read, &write, false)) {
      link->process = StartMirror(monitor, read, write, job_);
    }
    // Only the other process keeps these: a pipe ends with its last handle.
    for (HANDLE handle : {read, write}) {
      if (handle != nullptr) CloseHandle(handle);
    }
    if (link->process == nullptr) break;
    link->opening = std::move(result);
    links_[id] = link;
    std::thread(ReadFrom, link, inbox_).detach();
    std::thread(WriteTo, link).detach();
    return;
  }
  result->Success(Value(false));
}

void SuperScreen::Send(const std::string& id, const Value& message) {
  const auto link = links_.find(id);
  if (link == links_.end()) return;
  auto bytes =
      flutter::StandardMessageCodec::GetInstance().EncodeMessage(message);
  {
    std::lock_guard<std::mutex> lock(link->second->mutex);
    link->second->queue.push_back(std::move(*bytes));
  }
  link->second->changed.notify_all();
}

void SuperScreen::Close(const std::string& id) {
  const auto link = links_.find(id);
  if (link == links_.end()) return;
  const auto closing = link->second;
  links_.erase(link);
  closing->Stop();
  closing->Answer(false);
}

// static
void SuperScreen::ReadFrom(std::shared_ptr<Link> link,
                           std::shared_ptr<Inbox> inbox) {
  std::vector<uint8_t> bytes;
  while (ReadSuperScreenFrame(link->read, &bytes)) {
    const std::string line(bytes.begin(), bytes.end());
    const size_t end = line.find('\n');
    if (end == std::string::npos) continue;
    inbox->Add({link, line.substr(0, end), line.substr(end + 1)});
  }
  inbox->Add({link, "closed", ""});
}

// static
void SuperScreen::WriteTo(std::shared_ptr<Link> link) {
  while (true) {
    std::vector<uint8_t> bytes;
    {
      std::unique_lock<std::mutex> lock(link->mutex);
      link->changed.wait(
          lock, [&] { return link->stopped || !link->queue.empty(); });
      if (link->stopped) return;
      bytes = std::move(link->queue.front());
      link->queue.pop_front();
    }
    if (!WriteSuperScreenFrame(link->write, bytes)) return;
  }
}

void SuperScreen::HandleMessage(UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == WM_DISPLAYCHANGE) {
    // The other processes follow their monitors by themselves.
    Tell("displaysChanged", "");
  } else if (message == kInboxMessage) {
    ReadInbox();
  } else if (message == WM_POWERBROADCAST &&
             wparam == PBT_POWERSETTINGCHANGE) {
    const auto* setting =
        reinterpret_cast<const POWERBROADCAST_SETTING*>(lparam);
    if (setting->PowerSetting != kDisplayState) return;
    // 0 is off, 1 on, 2 dimmed. Sleeping monitors are often reported as
    // unplugged.
    const bool asleep = setting->Data[0] == 0;
    if (asleep != asleep_) {
      asleep_ = asleep;
      Tell(asleep ? "sleep" : "wake", "");
    }
  }
}

void SuperScreen::ReadInbox() {
  std::vector<Inbox::Entry> entries;
  {
    std::lock_guard<std::mutex> lock(inbox_->mutex);
    entries.swap(inbox_->entries);
  }
  for (const auto& entry : entries) {
    const std::string& id = entry.link->id;
    const auto link = links_.find(id);
    // Closed in the meantime, maybe opened again.
    if (link == links_.end() || link->second != entry.link) continue;
    if (entry.method == "closed") {
      links_.erase(link);
      entry.link->Stop();
      entry.link->Answer(false);
    } else if (entry.method == "ready") {
      entry.link->Answer(true);
    }
    Tell(entry.method, entry.method == "command" ? entry.argument : id);
  }
}

void SuperScreen::Tell(const std::string& method, const std::string& argument) {
  channel_->InvokeMethod(method, std::make_unique<Value>(argument));
}
