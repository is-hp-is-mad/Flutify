#include "taskbar_thumbnail.h"

#include <shobjidl.h>

#include <algorithm>
#include <cwchar>

#include "gdiplus_include.h"

#ifndef THBN_CLICKED
#define THBN_CLICKED 0x1800
#endif

namespace {

// Thumbnail toolbar button ids (WM_COMMAND LOWORD); kept away from menu ids
// that plugins may use on the same window.
constexpr UINT kPreviousId = 0x4650;
constexpr UINT kPlayPauseId = 0x4651;
constexpr UINT kNextId = 0x4652;

// WM_TIMER id for advancing the progress bar while playing.
constexpr UINT_PTR kProgressTimerId = 0x46505247;
constexpr UINT kProgressIntervalMs = 1000;

// Taskbar progress resolution: positions are scaled to this range, so the
// bar does not depend on the track length.
constexpr ULONGLONG kProgressTotal = 1000;

// Tooltips follow the Windows display language: previous, play, pause, next.
void LoadTips(std::wstring tips[4]) {
  const LANGID lang = GetUserDefaultUILanguage();
  const WORD primary = PRIMARYLANGID(lang);
  const WORD sub = SUBLANGID(lang);
  if (primary == LANG_CHINESE) {
    const bool traditional =
        sub == SUBLANG_CHINESE_TRADITIONAL || sub == SUBLANG_CHINESE_HONGKONG || sub == SUBLANG_CHINESE_MACAU;
    tips[0] = L"上一首";
    tips[1] = L"播放";
    tips[2] = traditional ? L"暫停" : L"暂停";
    tips[3] = L"下一首";
  } else if (primary == LANG_JAPANESE) {
    tips[0] = L"前の曲";
    tips[1] = L"再生";
    tips[2] = L"一時停止";
    tips[3] = L"次の曲";
  } else {
    tips[0] = L"Previous";
    tips[1] = L"Play";
    tips[2] = L"Pause";
    tips[3] = L"Next";
  }
}

// The taskbar and its thumbnail flyout follow the Windows mode (not the app
// mode): light when SystemUsesLightTheme is 1.
bool SystemUsesLightTheme() {
  DWORD value = 0;
  DWORD size = sizeof(value);
  return RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
                      L"SystemUsesLightTheme", RRF_RT_REG_DWORD, nullptr, &value, &size) == ERROR_SUCCESS &&
         value != 0;
}

// Draws one glyph on a transparent square of [size] pixels: white on the dark
// taskbar, near-black on the light one. Shapes are given in a 0..1 coordinate
// space.
HICON DrawGlyph(int size, int kind, bool dark) {
  Gdiplus::Bitmap bitmap(size, size, PixelFormat32bppARGB);
  {
    Gdiplus::Graphics g(&bitmap);
    g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
    g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHalf);
    g.Clear(Gdiplus::Color(0, 0, 0, 0));
    Gdiplus::SolidBrush brush(dark ? Gdiplus::Color(255, 26, 26, 26) : Gdiplus::Color(255, 255, 255, 255));
    const float s = static_cast<float>(size);
    auto pt = [s](float x, float y) { return Gdiplus::PointF(x * s, y * s); };
    auto bar = [&](float left, float right, float top, float bottom) {
      g.FillRectangle(&brush, left * s, top * s, (right - left) * s, (bottom - top) * s);
    };
    switch (kind) {
      case 0: {  // previous: bar + left-pointing triangle
        bar(0.22f, 0.34f, 0.20f, 0.80f);
        Gdiplus::PointF tri[] = {pt(0.80f, 0.20f), pt(0.80f, 0.80f), pt(0.36f, 0.50f)};
        g.FillPolygon(&brush, tri, 3);
        break;
      }
      case 1: {  // play
        Gdiplus::PointF tri[] = {pt(0.28f, 0.16f), pt(0.28f, 0.84f), pt(0.84f, 0.50f)};
        g.FillPolygon(&brush, tri, 3);
        break;
      }
      case 2:  // pause
        bar(0.24f, 0.42f, 0.18f, 0.82f);
        bar(0.58f, 0.76f, 0.18f, 0.82f);
        break;
      default: {  // next: right-pointing triangle + bar
        Gdiplus::PointF tri[] = {pt(0.20f, 0.20f), pt(0.20f, 0.80f), pt(0.64f, 0.50f)};
        g.FillPolygon(&brush, tri, 3);
        bar(0.66f, 0.78f, 0.20f, 0.80f);
        break;
      }
    }
  }
  HICON icon = nullptr;
  bitmap.GetHICON(&icon);
  return icon;
}

}  // namespace

TaskbarThumbnail::TaskbarThumbnail(HWND window, std::function<void(const char*)> on_button)
    : window_(window), on_button_(std::move(on_button)) {
  LoadTips(tips_);
  Gdiplus::GdiplusStartupInput input;
  if (Gdiplus::GdiplusStartup(&gdiplus_token_, &input, nullptr) != Gdiplus::Ok) {
    gdiplus_token_ = 0;
  }
  taskbar_created_message_ = RegisterWindowMessageW(L"TaskbarButtonCreated");
  // An elevated process would otherwise not receive these from Explorer.
  if (taskbar_created_message_ != 0) {
    ChangeWindowMessageFilterEx(window_, taskbar_created_message_, MSGFLT_ALLOW, nullptr);
  }
  ChangeWindowMessageFilterEx(window_, WM_COMMAND, MSGFLT_ALLOW, nullptr);
  CreateIcons();
  // The taskbar button usually appears later (the window is shown after the
  // first frame), which sends TaskbarButtonCreated; attaching now covers a
  // window that is already visible.
  Attach();
}

TaskbarThumbnail::~TaskbarThumbnail() {
  if (timer_running_) KillTimer(window_, kProgressTimerId);
  if (taskbar_) {
    taskbar_->SetProgressState(window_, TBPF_NOPROGRESS);
    taskbar_->Release();
    taskbar_ = nullptr;
  }
  DestroyIcons();
  if (gdiplus_token_ != 0) Gdiplus::GdiplusShutdown(gdiplus_token_);
}

void TaskbarThumbnail::Attach() {
  if (!taskbar_) {
    ITaskbarList3* list = nullptr;
    if (FAILED(CoCreateInstance(CLSID_TaskbarList, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&list)))) {
      return;
    }
    if (FAILED(list->HrInit())) {
      list->Release();
      return;
    }
    taskbar_ = list;
  }
  UpdateButtons();
  UpdateProgress();
}

void TaskbarThumbnail::CreateIcons() {
  DestroyIcons();
  if (gdiplus_token_ == 0) return;
  const UINT dpi = GetDpiForWindow(window_);
  const int size = GetSystemMetricsForDpi(SM_CXSMICON, dpi == 0 ? USER_DEFAULT_SCREEN_DPI : dpi);
  light_theme_ = SystemUsesLightTheme();
  for (int i = 0; i < kIconCount; i++) icons_[i] = DrawGlyph(size, i, light_theme_);
}

void TaskbarThumbnail::DestroyIcons() {
  for (auto& icon : icons_) {
    if (icon) DestroyIcon(icon);
    icon = nullptr;
  }
}

void TaskbarThumbnail::UpdateButtons() {
  if (!taskbar_) return;
  THUMBBUTTON buttons[3] = {};
  const UINT ids[3] = {kPreviousId, kPlayPauseId, kNextId};
  const int icons[3] = {kPrevious, playing_ ? kPause : kPlay, kNext};
  const bool enabled[3] = {can_previous_, true, can_next_};
  for (int i = 0; i < 3; i++) {
    THUMBBUTTON& b = buttons[i];
    b.dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
    b.iId = ids[i];
    b.hIcon = icons_[icons[i]];
    wcsncpy_s(b.szTip, tips_[icons[i]].c_str(), _TRUNCATE);
    b.dwFlags = THBF_ENABLED;
    if (!enabled[i]) b.dwFlags |= THBF_DISABLED;
    if (!has_track_) b.dwFlags |= THBF_HIDDEN;
  }
  if (!buttons_added_) {
    // Fails until the taskbar button exists; retried on TaskbarButtonCreated.
    buttons_added_ = SUCCEEDED(taskbar_->ThumbBarAddButtons(window_, 3, buttons));
  } else {
    taskbar_->ThumbBarUpdateButtons(window_, 3, buttons);
  }
}

int64_t TaskbarThumbnail::CurrentPosition() const {
  int64_t position = position_ms_;
  if (position_at_ != 0) position += static_cast<int64_t>(GetTickCount64() - position_at_);
  return std::clamp<int64_t>(position, 0, duration_ms_);
}

void TaskbarThumbnail::UpdateProgress() {
  if (!taskbar_) return;
  if (!has_track_ || duration_ms_ <= 0) {
    taskbar_->SetProgressState(window_, TBPF_NOPROGRESS);
    return;
  }
  // SetProgressValue switches the state to normal, so it goes before the
  // paused state.
  const auto done = static_cast<ULONGLONG>(CurrentPosition()) * kProgressTotal / static_cast<ULONGLONG>(duration_ms_);
  taskbar_->SetProgressValue(window_, done, kProgressTotal);
  taskbar_->SetProgressState(window_, playing_ ? TBPF_NORMAL : TBPF_PAUSED);
}

void TaskbarThumbnail::SyncTimer() {
  const bool want = has_track_ && duration_ms_ > 0 && position_at_ != 0;
  if (want && !timer_running_) {
    timer_running_ = SetTimer(window_, kProgressTimerId, kProgressIntervalMs, nullptr) != 0;
  } else if (!want && timer_running_) {
    KillTimer(window_, kProgressTimerId);
    timer_running_ = false;
  }
}

void TaskbarThumbnail::SetTrack(bool has_track, int64_t duration_ms) {
  const bool buttons_changed = has_track != has_track_;
  has_track_ = has_track;
  duration_ms_ = has_track ? std::max<int64_t>(duration_ms, 0) : 0;
  if (!has_track) {
    position_ms_ = 0;
    position_at_ = 0;
  }
  SyncTimer();
  if (buttons_changed) UpdateButtons();
  UpdateProgress();
}

void TaskbarThumbnail::SetPlayback(bool playing, bool buffering, int64_t position_ms, bool can_previous,
                                   bool can_next) {
  const bool buttons_changed = playing != playing_ || can_previous != can_previous_ || can_next != can_next_;
  playing_ = playing;
  can_previous_ = can_previous;
  can_next_ = can_next;
  position_ms_ = position_ms;
  // The position only advances while sound is actually playing.
  position_at_ = playing && !buffering ? GetTickCount64() : 0;
  SyncTimer();
  if (buttons_changed) UpdateButtons();
  UpdateProgress();
}

bool TaskbarThumbnail::HandleMessage(UINT message, WPARAM wparam, LPARAM lparam) {
  if (taskbar_created_message_ != 0 && message == taskbar_created_message_) {
    // Explorer (re)created the taskbar button: buttons and progress have to
    // be set again. Other code may listen for this too, so it is not consumed.
    buttons_added_ = false;
    Attach();
    return false;
  }
  switch (message) {
    case WM_COMMAND: {
      if (HIWORD(wparam) != THBN_CLICKED) return false;
      const UINT id = LOWORD(wparam);
      const char* name = nullptr;
      if (id == kPreviousId) {
        name = "previous";
      } else if (id == kPlayPauseId) {
        name = playing_ ? "pause" : "play";
      } else if (id == kNextId) {
        name = "next";
      }
      if (!name) return false;
      on_button_(name);
      return true;
    }
    case WM_TIMER:
      if (wparam != kProgressTimerId) return false;
      if (taskbar_ && position_at_ != 0 && duration_ms_ > 0) {
        const auto done =
            static_cast<ULONGLONG>(CurrentPosition()) * kProgressTotal / static_cast<ULONGLONG>(duration_ms_);
        taskbar_->SetProgressValue(window_, done, kProgressTotal);
      }
      return true;
    case WM_SETTINGCHANGE:
      // Switching the Windows mode between light and dark broadcasts
      // "ImmersiveColorSet"; redraw the glyphs only if the mode changed.
      if (lparam != 0 && wcscmp(reinterpret_cast<const wchar_t*>(lparam), L"ImmersiveColorSet") == 0 &&
          SystemUsesLightTheme() != light_theme_) {
        CreateIcons();
        UpdateButtons();
      }
      return false;
    case WM_DPICHANGED:
      // Icon size follows the window's DPI; the window itself still handles
      // the message.
      CreateIcons();
      UpdateButtons();
      return false;
    default:
      return false;
  }
}
