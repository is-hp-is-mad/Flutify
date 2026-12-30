#include "taskbar_widget_locator.h"

#include <UIAutomation.h>
#include <oleauto.h>

#include <algorithm>
#include <string>

namespace {

// Minimal RAII wrapper for COM interfaces (to avoid pulling WRL / ATL into
// one file).
template <typename T>
class ComPtr {
 public:
  ComPtr() = default;
  ~ComPtr() { Reset(); }
  ComPtr(const ComPtr&) = delete;
  ComPtr& operator=(const ComPtr&) = delete;

  T** Put() {
    Reset();
    return &ptr_;
  }
  T* operator->() const { return ptr_; }
  T* Get() const { return ptr_; }
  explicit operator bool() const { return ptr_ != nullptr; }
  void Reset() {
    if (ptr_) ptr_->Release();
    ptr_ = nullptr;
  }

 private:
  T* ptr_ = nullptr;
};

constexpr int kIntervalMs = 1000;

std::wstring CachedString(IUIAutomationElement* element, PROPERTYID property) {
  VARIANT value;
  VariantInit(&value);
  std::wstring result;
  if (SUCCEEDED(element->GetCachedPropertyValue(property, &value)) && value.vt == VT_BSTR && value.bstrVal) {
    result = value.bstrVal;
  }
  VariantClear(&value);
  return result;
}

std::wstring ClassOf(HWND window) {
  wchar_t name[128] = {};
  GetClassNameW(window, name, 128);
  return name;
}

// The new Win11 taskbar is drawn with XAML inside this child window.
bool IsClassicTaskbar(HWND tray) {
  return FindWindowExW(tray, nullptr, L"Windows.UI.Composition.DesktopWindowContentBridge", nullptr) == nullptr &&
         FindWindowExW(tray, nullptr, L"Windows.UI.Input.InputSite.WindowClass", nullptr) == nullptr;
}

// The app buttons of the classic taskbar are inside this window.
HWND TaskList(HWND tray) {
  HWND found = nullptr;
  EnumChildWindows(
      tray,
      [](HWND window, LPARAM param) -> BOOL {
        if (ClassOf(window) != L"MSTaskListWClass") return TRUE;
        *reinterpret_cast<HWND*>(param) = window;
        return FALSE;
      },
      reinterpret_cast<LPARAM>(&found));
  return found;
}

// Visible windows directly on the classic taskbar: its own (Start, search, the
// system tray, toolbars) and those of other programs, such as a network speed
// display. The band with the app buttons is left out, since it spans all the
// free room.
void CollectClassicWindows(HWND tray, const RECT& tray_rect, TaskbarWidgetLocator::Bounds* out) {
  const int width = tray_rect.right - tray_rect.left;
  auto add_children = [&](HWND parent, bool in_rebar) {
    for (HWND child = GetWindow(parent, GW_CHILD); child; child = GetWindow(child, GW_HWNDNEXT)) {
      DWORD process = 0;
      GetWindowThreadProcessId(child, &process);
      if (process == GetCurrentProcessId() || !IsWindowVisible(child)) continue;
      const auto cls = ClassOf(child);
      if (cls == L"ReBarWindow32" || cls == L"WorkerW" || cls == L"MSTaskSwWClass" || cls == L"MSTaskListWClass") continue;
      RECT box{};
      if (!GetWindowRect(child, &box) || box.bottom <= tray_rect.top || box.top >= tray_rect.bottom) continue;
      const int left = (std::max)(0L, box.left - tray_rect.left);
      const int right = (std::min)(static_cast<LONG>(width), box.right - tray_rect.left);
      // A transparent layer over the whole taskbar isn't in the way
      if (right <= left || (right - left > width / 2 && cls != L"TrayNotifyWnd")) continue;
      out->occupied.push_back({left, right});
      if (cls == L"TrayNotifyWnd") {
        out->tray_left = left;
      } else if (!in_rebar && (cls == L"Start" || cls == L"TrayDummySearchControl" || cls == L"TrayButton")) {
        out->icons_left = out->icons_left < 0 ? left : (std::min)(out->icons_left, left);
        out->icons_right = (std::max)(out->icons_right, right);
      }
    }
  };
  add_children(tray, false);
  if (HWND rebar = FindWindowExW(tray, nullptr, L"ReBarWindow32", nullptr)) add_children(rebar, true);
}

}  // namespace

TaskbarWidgetLocator::~TaskbarWidgetLocator() { Stop(); }

void TaskbarWidgetLocator::Start() {
  if (running_.exchange(true)) return;
  thread_ = std::thread([this] { Run(); });
}

void TaskbarWidgetLocator::Stop() {
  running_ = false;
  if (thread_.joinable()) thread_.join();
}

TaskbarWidgetLocator::Bounds TaskbarWidgetLocator::bounds() const {
  std::lock_guard<std::mutex> lock(mutex_);
  return bounds_;
}

void TaskbarWidgetLocator::Run() {
  if (FAILED(CoInitializeEx(nullptr, COINIT_MULTITHREADED))) return;
  {
    ComPtr<IUIAutomation> uia;
    ComPtr<IUIAutomationCondition> condition;
    ComPtr<IUIAutomationCacheRequest> cache;
    if (SUCCEEDED(CoCreateInstance(__uuidof(CUIAutomation), nullptr, CLSCTX_INPROC_SERVER, __uuidof(IUIAutomation),
                                   reinterpret_cast<void**>(uia.Put())))) {
      uia->CreateTrueCondition(condition.Put());
      if (SUCCEEDED(uia->CreateCacheRequest(cache.Put()))) {
        cache->AddProperty(UIA_AutomationIdPropertyId);
        cache->AddProperty(UIA_ClassNamePropertyId);
        cache->AddProperty(UIA_BoundingRectanglePropertyId);
        cache->AddProperty(UIA_IsOffscreenPropertyId);
        cache->AddProperty(UIA_ControlTypePropertyId);
        cache->AddProperty(UIA_ProcessIdPropertyId);
        cache->put_AutomationElementMode(AutomationElementMode_None);
      }
    }

    int null_runs = 0;
    HWND previous_tray = nullptr;
    while (running_) {
      Bounds next;
      if (uia && condition && cache) {
        HWND tray_hwnd = FindWindowW(L"Shell_TrayWnd", nullptr);
        if (tray_hwnd != previous_tray) null_runs = 0;
        previous_tray = tray_hwnd;
        RECT tray_rect{};
        ComPtr<IUIAutomationElement> tray;
        ComPtr<IUIAutomationElementArray> elements;
        if (tray_hwnd && GetWindowRect(tray_hwnd, &tray_rect) &&
            SUCCEEDED(uia->ElementFromHandle(tray_hwnd, tray.Put())) && tray &&
            SUCCEEDED(tray->FindAllBuildCache(TreeScope_Descendants, condition.Get(), cache.Get(), elements.Put())) && elements) {
          next.taskbar = tray_hwnd;
          next.width = tray_rect.right - tray_rect.left;
          next.height = tray_rect.bottom - tray_rect.top;
          next.classic = IsClassicTaskbar(tray_hwnd);
          RECT list_rect{};
          if (next.classic) {
            CollectClassicWindows(tray_hwnd, tray_rect, &next);
            HWND list = TaskList(tray_hwnd);
            if (!list || !GetWindowRect(list, &list_rect)) list_rect = {};
          }
          int count = 0;
          elements->get_Length(&count);
          for (int i = 0; i < count; ++i) {
            ComPtr<IUIAutomationElement> element;
            RECT box{};
            BOOL offscreen = TRUE;
            if (FAILED(elements->GetElement(i, element.Put())) || !element ||
                FAILED(element->get_CachedBoundingRectangle(&box)) ||
                FAILED(element->get_CachedIsOffscreen(&offscreen)) || offscreen ||
                box.right <= box.left || box.bottom <= box.top ||
                box.bottom <= tray_rect.top || box.top >= tray_rect.bottom) continue;
            const auto id = CachedString(element.Get(), UIA_AutomationIdPropertyId);
            const auto cls = CachedString(element.Get(), UIA_ClassNamePropertyId);
            const int left = (std::max)(0L, box.left - tray_rect.left);
            const int right = (std::min)(static_cast<LONG>(next.width), box.right - tray_rect.left);
            if (next.classic) {
              // Our own controls and those in the system tray (taken as a
              // whole) don't count
              int process = 0;
              CONTROLTYPEID type = 0;
              element->get_CachedProcessId(&process);
              element->get_CachedControlType(&type);
              if (process == static_cast<int>(GetCurrentProcessId())) continue;
              if (next.tray_left >= 0 && left >= next.tray_left) continue;
              if (type != UIA_ButtonControlTypeId && type != UIA_SplitButtonControlTypeId &&
                  type != UIA_MenuItemControlTypeId && type != UIA_ListItemControlTypeId &&
                  type != UIA_TabItemControlTypeId) continue;
              if (right - left > next.width / 2) continue;
              next.occupied.push_back({left, right});
              const LONG middle = (box.left + box.right) / 2;
              if (middle < list_rect.left || middle >= list_rect.right) continue;
              next.app_buttons++;
              next.icons_left = next.icons_left < 0 ? left : (std::min)(next.icons_left, left);
              next.icons_right = (std::max)(next.icons_right, right);
            } else if (id == L"WidgetsButton") {
              next.widget_left = left;
              next.widget_right = right;
              next.occupied.push_back({left, right});
            } else if (cls == L"Taskbar.TaskListButtonAutomationPeer" || id.rfind(L"Appid:", 0) == 0 ||
                       id == L"StartButton" || id == L"SearchButton" || id == L"TaskViewButton" ||
                       id == L"CopilotButton" || id == L"ChatButton" || id == L"OverflowButton") {
              next.icons_left = next.icons_left < 0 ? left : (std::min)(next.icons_left, left);
              next.icons_right = (std::max)(next.icons_right, right);
              next.app_buttons++;
              next.occupied.push_back({left, right});
            } else if (cls.rfind(L"SystemTray.", 0) == 0) {
              next.tray_left = next.tray_left < 0 ? left : (std::min)(next.tray_left, left);
            }
          }
          // The system tray reaches to the end of the taskbar
          if (!next.classic && next.tray_left >= 0) next.occupied.push_back({next.tray_left, next.width});
          if (next.widget_right < 0) {
            if (++null_runs >= 2) next.widget_right = kNone;
          } else {
            null_runs = 0;
          }
        } else {
          null_runs = 0;
        }
      }
      {
        std::lock_guard<std::mutex> lock(mutex_);
        bounds_ = next;
      }
      for (int waited = 0; waited < kIntervalMs && running_; waited += 100) Sleep(100);
    }
  }
  CoUninitialize();
}
