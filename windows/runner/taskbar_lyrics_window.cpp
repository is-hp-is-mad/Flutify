#include "taskbar_lyrics_window.h"

#include <shellapi.h>
#include <shlwapi.h>

#include <algorithm>
#include <cmath>
#include <optional>

using taskbar_lyrics::Event;
using Button = TaskbarLyricsPainter::Button;

namespace {

constexpr wchar_t kHostClass[] = L"FlutifyTaskbarLyricsHost";
constexpr wchar_t kLyricClass[] = L"FlutifyTaskbarLyrics";
constexpr UINT_PTR kTimerId = 1;
constexpr UINT kWakeMessage = WM_APP + 1;

// Duration of the line-change scroll-up animation; how early lyrics switch
// lines (same as the in-app lyrics view, offsetting the delay of progress
// pushes and animation).
constexpr ULONGLONG kAnimMs = 300;
constexpr int64_t kLeadMs = 300;

// How long the first measurement of the taskbar buttons may take.
constexpr ULONGLONG kMeasureMs = 3000;

// Word-by-word sweep: repaint interval while a word is being sung; if the next
// word starts within this time we switch to this frame rate early too, so its
// start doesn't light up a beat late;
// sweep progress is quantized into this many steps in the frame signature (no
// repaint until progress reaches the next step). The sweep uses the real
// progress, without the line-switch lead (same as in the app).
constexpr UINT kKaraokeFrameMs = 33;
constexpr int64_t kKaraokeWakeMs = 120;
constexpr float kKaraokeSteps = 120.0f;

// Word-by-word lift (same as the in-app player screen): each word, from when
// it starts (kFloatLeadMs early), eases out up to the top over
// max(kFloatMinMs, word duration), then stays there until the line changes.
// Lift progress is quantized into this many steps in the frame signature.
constexpr int64_t kFloatLeadMs = 100;
constexpr int64_t kFloatMinMs = 1000;
constexpr float kFloatSteps = 48.0f;

// CSS ease-out (cubic-bezier(0, 0, 0.58, 1)): solve the Bezier parameter for a
// known x, then take the y.
float EaseOut(float x) {
  if (x <= 0) return 0;
  if (x >= 1) return 1;
  constexpr float x1 = 0.0f, x2 = 0.58f, y1 = 0.0f, y2 = 1.0f;
  auto bezier = [](float t, float p1, float p2) {
    const float u = 1 - t;
    return 3 * u * u * t * p1 + 3 * u * t * t * p2 + t * t * t;
  };
  float lo = 0, hi = 1, t = x;
  for (int i = 0; i < 24; i++) {
    t = (lo + hi) / 2;
    if (bezier(t, x1, x2) < x) {
      lo = t;
    } else {
      hi = t;
    }
  }
  return bezier(t, y1, y2);
}

// A word's current lift progress (0 ~ 1, eased).
float FloatProgress(int64_t now_ms, const taskbar_lyrics::Word& word) {
  const int64_t t = now_ms + kFloatLeadMs - word.start_ms;
  if (t <= 0) return 0;
  const int64_t duration = (std::max)(kFloatMinMs, word.end_ms - word.start_ms);
  return EaseOut(static_cast<float>(t) / static_cast<float>(duration));
}

// Menu commands.
enum MenuCommand : UINT { kMenuOpen = 1, kMenuRefetch, kMenuDisable };

bool PointIn(const Gdiplus::Rect& r, POINT p) {
  return p.x >= r.X && p.x < r.X + r.Width && p.y >= r.Y && p.y < r.Y + r.Height;
}

bool SystemUsesLightTheme() {
  DWORD value = 0;
  DWORD size = sizeof(value);
  return RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
                      L"SystemUsesLightTheme", RRF_RT_REG_DWORD, nullptr, &value, &size) == ERROR_SUCCESS &&
         value != 0;
}

// Captures a screen rectangle as 32bpp pixels (top-down, 0xAARRGGBB). Returns
// empty on failure.
std::vector<uint32_t> CaptureScreen(int left, int top, int width, int height) {
  std::vector<uint32_t> pixels;
  if (width <= 0 || height <= 0) return pixels;
  HDC screen = GetDC(nullptr);
  HDC mem = CreateCompatibleDC(screen);
  BITMAPINFO info{};
  info.bmiHeader.biSize = sizeof(info.bmiHeader);
  info.bmiHeader.biWidth = width;
  info.bmiHeader.biHeight = -height;
  info.bmiHeader.biPlanes = 1;
  info.bmiHeader.biBitCount = 32;
  void* bits = nullptr;
  HBITMAP bitmap = CreateDIBSection(screen, &info, DIB_RGB_COLORS, &bits, nullptr, 0);
  if (bitmap) {
    HGDIOBJ old = SelectObject(mem, bitmap);
    if (BitBlt(mem, 0, 0, width, height, screen, left, top, SRCCOPY)) {
      const auto* p = static_cast<const uint32_t*>(bits);
      pixels.assign(p, p + static_cast<size_t>(width) * height);
    }
    SelectObject(mem, old);
    DeleteObject(bitmap);
  }
  DeleteDC(mem);
  ReleaseDC(nullptr, screen);
  return pixels;
}

int Luma(uint32_t c) { return (((c >> 16) & 255) * 299 + ((c >> 8) & 255) * 587 + (c & 255) * 114) / 1000; }

}  // namespace

TaskbarLyricsWindow::TaskbarLyricsWindow(HWND app_window, taskbar_lyrics::Shared* shared)
    : app_window_(app_window), shared_(shared) {
  dark_text_ = SystemUsesLightTheme();
  // Return only once the host window is created (or creation failed), so Wake /
  // the destructor can post messages afterwards
  HANDLE ready = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  thread_ = std::thread([this, ready] { ThreadMain(ready); });
  WaitForSingleObject(ready, INFINITE);
  CloseHandle(ready);
}

TaskbarLyricsWindow::~TaskbarLyricsWindow() {
  if (HWND host = host_.load()) PostMessageW(host, WM_CLOSE, 0, 0);
  if (thread_.joinable()) thread_.join();
}

void TaskbarLyricsWindow::Wake() {
  if (HWND host = host_.load()) PostMessageW(host, kWakeMessage, 0, 0);
}

void TaskbarLyricsWindow::ThreadMain(HANDLE ready) {
  HINSTANCE instance = GetModuleHandleW(nullptr);
  static bool registered = false;
  if (!registered) {
    WNDCLASSW host_class{};
    host_class.lpfnWndProc = HostProc;
    host_class.hInstance = instance;
    host_class.lpszClassName = kHostClass;
    RegisterClassW(&host_class);
    WNDCLASSW lyric_class{};
    lyric_class.lpfnWndProc = LyricProc;
    lyric_class.hInstance = instance;
    lyric_class.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    lyric_class.lpszClassName = kLyricClass;
    RegisterClassW(&lyric_class);
    registered = true;
  }

  painter_ = std::make_unique<TaskbarLyricsPainter>();
  HWND host = CreateWindowExW(WS_EX_TOOLWINDOW, kHostClass, L"", WS_POPUP, 0, 0, 0, 0, nullptr, nullptr, instance,
                              this);
  host_ = host;
  SetEvent(ready);  // ready must not be used after this (the constructor closes it right away)
  if (!host) {
    painter_.reset();
    return;
  }
  locator_.Start();
  SetInterval(100);
  Tick();

  MSG msg;
  while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
    TranslateMessage(&msg);
    DispatchMessageW(&msg);
  }

  locator_.Stop();
  art_.reset();
  painter_.reset();
  if (surface_dc_) {
    SelectObject(surface_dc_, surface_old_);
    DeleteObject(surface_bitmap_);
    DeleteDC(surface_dc_);
  }
}

LRESULT CALLBACK TaskbarLyricsWindow::HostProc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == WM_NCCREATE) {
    auto* create = reinterpret_cast<CREATESTRUCTW*>(lparam);
    SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(create->lpCreateParams));
  }
  auto* self = reinterpret_cast<TaskbarLyricsWindow*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
  if (self) {
    switch (message) {
      case WM_TIMER:
      case kWakeMessage:
        self->Tick();
        return 0;
      case WM_CLOSE:
        DestroyWindow(hwnd);
        return 0;
      case WM_DESTROY:
        KillTimer(hwnd, kTimerId);
        if (self->lyric_) DestroyWindow(self->lyric_);
        self->lyric_ = nullptr;
        self->host_ = nullptr;
        PostQuitMessage(0);
        return 0;
    }
  }
  return DefWindowProcW(hwnd, message, wparam, lparam);
}

LRESULT CALLBACK TaskbarLyricsWindow::LyricProc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == WM_NCCREATE) {
    auto* create = reinterpret_cast<CREATESTRUCTW*>(lparam);
    SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(create->lpCreateParams));
  }
  auto* self = reinterpret_cast<TaskbarLyricsWindow*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
  if (self) return self->OnLyricMessage(hwnd, message, wparam, lparam);
  return DefWindowProcW(hwnd, message, wparam, lparam);
}

LRESULT TaskbarLyricsWindow::OnLyricMessage(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
  switch (message) {
    case WM_MOUSEACTIVATE:
      return MA_NOACTIVATE;  // clicks don't steal focus
    case WM_SETCURSOR:
      if (control_active_ && hovered_button_ != Button::kNone) {
        SetCursor(LoadCursorW(nullptr, IDC_HAND));
        return TRUE;
      }
      break;
    case WM_LBUTTONUP: {
      const POINT p{static_cast<short>(LOWORD(lparam)), static_cast<short>(HIWORD(lparam))};
      if (!control_active_) {
        Post(Event::kOpen);
      } else if (PointIn(layout_.previous, p)) {
        Post(Event::kPrevious);
      } else if (PointIn(layout_.play, p)) {
        Post(Event::kToggle);
      } else if (PointIn(layout_.next, p)) {
        Post(Event::kNext);
      } else if (PointIn(layout_.info, p)) {
        Post(Event::kOpen);
      }
      return 0;
    }
    case WM_RBUTTONUP:
      ShowMenu();
      return 0;
    case WM_NCDESTROY:
      // When Explorer restarts, the taskbar is destroyed along with its child
      // windows: recreate on the next frame
      if (lyric_ == hwnd) lyric_ = nullptr;
      frame_signature_.clear();
      break;
  }
  return DefWindowProcW(hwnd, message, wparam, lparam);
}

void TaskbarLyricsWindow::Post(Event event) { PostMessageW(app_window_, taskbar_lyrics::kEventMessage, static_cast<WPARAM>(event), 0); }

void TaskbarLyricsWindow::ShowMenu() {
  HWND host = host_.load();
  if (!host) return;
  HMENU menu = CreatePopupMenu();
  AppendMenuW(menu, MF_STRING, kMenuOpen, labels_.open.c_str());
  AppendMenuW(menu, MF_STRING, kMenuRefetch, labels_.refetch.c_str());
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kMenuDisable, labels_.disable.c_str());
  POINT pt;
  GetCursorPos(&pt);
  // The menu owner must be the foreground window, or the menu won't close when
  // clicking elsewhere (the standard approach for tray menus)
  SetForegroundWindow(host);
  const UINT command = static_cast<UINT>(
      TrackPopupMenuEx(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON | TPM_NONOTIFY | TPM_BOTTOMALIGN, pt.x, pt.y, host,
                       nullptr));
  PostMessageW(host, WM_NULL, 0, 0);
  DestroyMenu(menu);
  switch (command) {
    case kMenuOpen:
      Post(Event::kOpen);
      break;
    case kMenuRefetch:
      Post(Event::kRefetch);
      break;
    case kMenuDisable:
      Post(Event::kDisable);
      break;
  }
}

void TaskbarLyricsWindow::SetInterval(UINT ms) {
  if (ms == interval_) return;
  interval_ = ms;
  if (HWND host = host_.load()) SetTimer(host, kTimerId, ms, nullptr);
}

// ================= Per frame =================

void TaskbarLyricsWindow::Tick() {
  SyncState();
  if (!has_track_) {
    if (lyric_ && IsWindowVisible(lyric_)) ShowWindow(lyric_, SW_HIDE);
    SetInterval(250);
    return;
  }
  if (!EnsureEmbedded()) {
    SetInterval(1000);  // taskbar missing (Explorer restarting): try again later
    return;
  }
  const ULONGLONG now = GetTickCount64();
  if (vertical_taskbar_) {
    // Vertical taskbar: feature disabled. Stay hidden and re-check every second
    // (Reflow updates the flag); restores itself once moved back to horizontal.
    if (lyric_ && IsWindowVisible(lyric_)) ShowWindow(lyric_, SW_HIDE);
    if (now - last_housekeep_ >= 1000) {
      last_housekeep_ = now;
      Reflow(false);
    }
    SetInterval(250);
    return;
  }
  if (now - last_housekeep_ >= 1000) {
    last_housekeep_ = now;
    Housekeep();
  }
  if (vertical_taskbar_ || width_ <= 0) {
    if (IsWindowVisible(lyric_)) ShowWindow(lyric_, SW_HIDE);
    SetInterval(250);
    return;
  }
  if (!IsWindowVisible(lyric_)) ShowWindow(lyric_, SW_SHOWNA);
  UpdateHover();
  Render();
  const bool animating = !control_active_ && now - anim_start_ < kAnimMs + 60;
  SetInterval(animating ? 16 : (karaoke_running_ ? kKaraokeFrameMs : 100));
}

void TaskbarLyricsWindow::SyncState() {
  std::vector<uint8_t> art;
  bool art_changed = false;
  {
    std::lock_guard<std::mutex> lock(shared_->mutex);
    if (shared_->track_version != track_version_) {
      track_version_ = shared_->track_version;
      has_track_ = shared_->has_track;
      title_ = shared_->title;
      artist_ = shared_->artist;
      frame_signature_.clear();
    }
    if (shared_->art_version != art_version_) {
      art_version_ = shared_->art_version;
      art = shared_->art;
      art_changed = true;
    }
    if (shared_->lyrics_version != lyrics_version_) {
      lyrics_version_ = shared_->lyrics_version;
      lines_ = shared_->lines;
      display_index_ = -2;
      frame_signature_.clear();
    }
    if (shared_->style_version != style_version_) {
      style_version_ = shared_->style_version;
      if (shared_->style.offset != style_.offset) last_housekeep_ = 0;  // move it now, not in a second
      style_ = shared_->style;
      labels_ = shared_->labels;
      frame_signature_.clear();
    }
    playing_ = shared_->playing;
    mute_button_ = shared_->mute_button;
    muted_ = shared_->muted;
    anchor_ms_ = shared_->anchor_ms;
    anchor_tick_ = shared_->anchor_tick;
  }
  // Decode outside the lock: decoding a large cover takes a few milliseconds
  if (art_changed) {
    DecodeArt(art);
    frame_signature_.clear();
  }
}

// Crop the cover to a centered square and scale it to 72px, so a large image
// isn't scaled every frame.
void TaskbarLyricsWindow::DecodeArt(const std::vector<uint8_t>& bytes) {
  art_.reset();
  if (bytes.empty()) return;
  IStream* stream = SHCreateMemStream(bytes.data(), static_cast<UINT>(bytes.size()));
  if (!stream) return;
  {
    std::unique_ptr<Gdiplus::Bitmap> source(Gdiplus::Bitmap::FromStream(stream));
    if (source && source->GetLastStatus() == Gdiplus::Ok) {
      const int w = static_cast<int>(source->GetWidth()), h = static_cast<int>(source->GetHeight());
      const int side = (std::min)(w, h);
      constexpr int kTarget = 72;
      auto square = std::make_unique<Gdiplus::Bitmap>(kTarget, kTarget, PixelFormat32bppPARGB);
      Gdiplus::Graphics g(square.get());
      g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
      g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHalf);
      g.DrawImage(source.get(), Gdiplus::Rect(0, 0, kTarget, kTarget), (w - side) / 2, (h - side) / 2, side, side,
                  Gdiplus::UnitPixel);
      art_ = std::move(square);
    }
  }
  stream->Release();
}

int64_t TaskbarLyricsWindow::PositionMs() const {
  if (!playing_) return anchor_ms_;
  return anchor_ms_ + static_cast<int64_t>(GetTickCount64() - anchor_tick_);
}

Gdiplus::Color TaskbarLyricsWindow::TextColor() const {
  using taskbar_lyrics::ColorMode;
  constexpr Gdiplus::ARGB kDark = 0xFF141414;
  constexpr Gdiplus::ARGB kWhite = 0xFFFFFFFF;
  switch (style_.mode) {
    case ColorMode::kWhite:
      return Gdiplus::Color(kWhite);
    case ColorMode::kBlack:
      return Gdiplus::Color(kDark);
    case ColorMode::kCustom:
      return Gdiplus::Color(style_.custom);
    case ColorMode::kAccent:
      return Gdiplus::Color(dark_text_ ? style_.accent_on_light : style_.accent_on_dark);
    case ColorMode::kAuto:
    default:
      return Gdiplus::Color(dark_text_ ? kDark : kWhite);
  }
}

// ================= Embedding and layout =================

bool TaskbarLyricsWindow::EnsureEmbedded() {
  HWND tray = FindWindowW(L"Shell_TrayWnd", nullptr);
  if (!tray) return false;
  if (lyric_ && IsWindow(lyric_) && GetParent(lyric_) == tray) return true;
  if (lyric_ && IsWindow(lyric_)) DestroyWindow(lyric_);
  tray_ = tray;
  tray_since_ = GetTickCount64();
  Reflow(true);
  lyric_ = CreateWindowExW(WS_EX_LAYERED | WS_EX_NOACTIVATE, kLyricClass, L"Flutify Lyrics",
                           WS_CHILD | WS_CLIPSIBLINGS, x_, y_, width_, height_, tray, nullptr,
                           GetModuleHandleW(nullptr), this);
  frame_signature_.clear();
  last_housekeep_ = GetTickCount64();
  return lyric_ != nullptr;
}

// Once per second: stay on top of the taskbar's child windows, re-lay out on
// widget / icon area changes, and sample how light the background is.
void TaskbarLyricsWindow::Housekeep() {
  SetWindowPos(lyric_, HWND_TOP, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
  Reflow(false);
  using taskbar_lyrics::ColorMode;
  if (style_.mode == ColorMode::kAuto || style_.mode == ColorMode::kAccent) SampleBackground();
}

// Returns true when the taskbar is on the left / right edge of the screen
// (lyrics are disabled then). Prefers ABM_GETTASKBARPOS, falling back to the
// aspect ratio of the taskbar rectangle on failure.
bool TaskbarLyricsWindow::DetectVerticalTaskbar() {
  APPBARDATA abd{};
  abd.cbSize = sizeof(abd);
  abd.hWnd = tray_;
  if (SHAppBarMessage(ABM_GETTASKBARPOS, &abd)) {
    vertical_taskbar_ = abd.uEdge == ABE_LEFT || abd.uEdge == ABE_RIGHT;
    return vertical_taskbar_;
  }
  RECT tray{};
  if (GetWindowRect(tray_, &tray)) {
    vertical_taskbar_ = (tray.right - tray.left) < (tray.bottom - tray.top);
  }
  return vertical_taskbar_;
}

// Win11: TaskbarAl=1 under HKCU\...\Explorer\Advanced means centered icons; 0
// means left-aligned.
// Win10 has no such value; taskbar icons are always left-aligned.
bool TaskbarLyricsWindow::IconsCentered() const {
  DWORD value = 0;
  DWORD size = sizeof(value);
  return RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Advanced",
                      L"TaskbarAl", RRF_RT_REG_DWORD, nullptr, &value, &size) == ERROR_SUCCESS &&
         value != 0;
}

// The new Win11 taskbar is drawn with XAML and has a
// DesktopWindowContentBridge child window under Shell_TrayWnd; Win10 doesn't.
bool TaskbarLyricsWindow::IsXamlTaskbar() const {
  return FindWindowExW(tray_, nullptr, L"Windows.UI.Composition.DesktopWindowContentBridge", nullptr) != nullptr ||
         FindWindowExW(tray_, nullptr, L"Windows.UI.Input.InputSite.WindowClass", nullptr) != nullptr;
}

void TaskbarLyricsWindow::Reflow(bool force) {
  RECT tray{};
  if (!GetWindowRect(tray_, &tray)) return;
  // Re-check the taskbar position on every re-layout: a vertical taskbar
  // disables the feature outright (Tick takes care of hiding the window).
  if (DetectVerticalTaskbar()) return;
  const int tray_width = tray.right - tray.left;
  const int tray_height = tray.bottom - tray.top;
  const UINT dpi = GetDpiForWindow(tray_);
  scale_ = dpi > 0 ? dpi / 96.0 : 1.0;
  const int height = tray_height - static_cast<int>(6 * scale_);
  const int y = (tray_height - height) / 2;
  const auto bounds = locator_.bounds();
  const bool measured = bounds.taskbar == tray_ && bounds.width == tray_width && bounds.height == tray_height;
  const int gap = static_cast<int>(12 * scale_);

  // The classic taskbar (Win10, or restored on Win11 by StartAllBack /
  // ExplorerPatcher) ignores TaskbarAl: the registry usually still holds Win11's
  // default "centered", and following it computes a width of 0, so lyrics never
  // show (issue #57).
  const bool xaml = IsXamlTaskbar();
  const int min_width = static_cast<int>(140 * scale_);
  const int default_width = static_cast<int>(200 * scale_);
  // A classic taskbar with no app button may just be one that can't be read
  const bool buttons_known = measured && (xaml || bounds.app_buttons > 0);
  int x, width;
  if (xaml && IconsCentered()) {
    // Win11 centered icons: place on the left, from the right edge of the weather
    // widget to the left edge of the centered icon area (ReBarWindow32).
    // If the right bound can't be found, use 1/3 of the taskbar width.
    int right = tray_width / 3;
    int rebar_left = right;
    HWND rebar = FindWindowExW(tray_, nullptr, L"ReBarWindow32", nullptr);
    RECT rr{};
    if (rebar && GetWindowRect(rebar, &rr) && rr.left > tray.left) {
      rebar_left = rr.left - tray.left;
      right = rebar_left - static_cast<int>(14 * scale_);
    }
    if (measured && bounds.icons_left >= 0) {
      rebar_left = bounds.icons_left;
      right = rebar_left - gap;
    }
    x = MeasureWidgetRight(tray, rebar_left);
    width = (std::max)(0, right - x);
    // Too little room there: let the placement below look for more elsewhere
    if (measured && width < min_width) width = default_width;
  } else {
    // Left-aligned icons: use the gap between the actual buttons and the system
    // tray, centered within it.
    int right = tray_width - static_cast<int>(10 * scale_);
    HWND notify = FindWindowExW(tray_, nullptr, L"TrayNotifyWnd", nullptr);
    RECT nr{};
    if (notify && GetWindowRect(notify, &nr) && nr.left > tray.left) {
      right = nr.left - tray.left - static_cast<int>(10 * scale_);
    }
    int left = static_cast<int>(8 * scale_);
    if (measured && bounds.icons_right >= 0) {
      left = bounds.icons_right + gap;
      if (bounds.tray_left >= 0) right = (std::min)(right, bounds.tray_left - gap);
      if (bounds.widget_left >= 0) {
        if (bounds.widget_left > (left + right) / 2) {
          right = (std::min)(right, bounds.widget_left - gap);
        } else {
          left = (std::max)(left, bounds.widget_right + gap);
        }
      }
    } else if (xaml) {
      // UIA not ready yet or Explorer restarting: don't use a ReBar bound that is too
      // small and would cover app buttons.
      left = right;
    }
    if (xaml || buttons_known) {
      width = (std::max)(default_width, tray_width / 3);
      width = (std::min)(width, (std::max)(right - left, 0));
      x = left + (right - left - width) / 2;
      if (measured && width < min_width) {
        width = default_width;
        x = right - width;
      }
    } else {
      // The app buttons can't be seen: place next to the system tray, a bit
      // narrower, to avoid covering buttons where possible.
      width = (std::max)(default_width, tray_width / 4);
      width = (std::min)(width, (std::max)(right - left, 0));
      x = right - width;
    }
  }
  // The user's own correction
  x += tray_width * style_.offset / 100;
  bool compact = false;
  if (measured) {
    // Off every button, wherever the lyrics were wanted (issue #57)
    taskbar_lyrics::PlacementLimits limits;
    limits.taskbar_width = tray_width;
    limits.gap = gap;
    limits.min_width = min_width;
    limits.icon_width = height;
    limits.icon_gap = static_cast<int>(4 * scale_);
    const auto place = taskbar_lyrics::PlaceOnTaskbar({x, x + width}, bounds.occupied, limits);
    x = place.x;
    width = place.width;
    compact = place.compact;
  } else {
    // Hide when there isn't enough room, so text and hover controls don't crowd
    // onto system buttons. On a classic taskbar, also until the buttons had
    // time to be measured.
    if (width < min_width || (!xaml && GetTickCount64() - tray_since_ < kMeasureMs)) width = 0;
    x = (std::max)(0, (std::min)(x, tray_width - width));
  }
  const bool shape_changed = compact != compact_;
  compact_ = compact;
  NoteLayout(bounds, measured, width);

  const int tolerance = static_cast<int>(4 * scale_);
  if (force || shape_changed || (width == 0) != (width_ == 0) || std::abs(x - x_) > tolerance || std::abs(width - width_) > tolerance || height != height_ ||
      y != y_) {
    x_ = x;
    y_ = y;
    width_ = width;
    height_ = height;
    frame_signature_.clear();
    if (lyric_ && !force) SetWindowPos(lyric_, HWND_TOP, x_, y_, width_, height_, SWP_NOACTIVATE);
  }
}

// Tells the app's log how the lyrics were placed, whenever the kind of placement
// changes: what a taskbar changed by another program looks like can't be told
// from a screenshot.
void TaskbarLyricsWindow::NoteLayout(const TaskbarWidgetLocator::Bounds& bounds, bool measured, int width) {
  std::wstring note = !measured ? L"unmeasured" : bounds.classic ? L"classic" : L"win11";
  if (measured && bounds.app_buttons == 0) note += L", no app buttons found";
  note += width == 0 ? L", hidden" : compact_ ? L", icon" : L", lyrics";
  if (note == layout_note_) return;
  layout_note_ = note;
  if (measured) {
    note += L" (buttons " + std::to_wstring(bounds.app_buttons) + L" to " + std::to_wstring(bounds.icons_right) +
            L", tray " + std::to_wstring(bounds.tray_left) + L", taskbar " + std::to_wstring(bounds.width) + L")";
  }
  {
    std::lock_guard<std::mutex> lock(shared_->mutex);
    shared_->layout_note = note;
  }
  Post(Event::kLayout);
}

int TaskbarLyricsWindow::MeasureWidgetRight(const RECT& tray, int rebar_left) {
  const auto bounds = locator_.bounds();
  const int uia = bounds.taskbar == tray_ && bounds.width == tray.right - tray.left && bounds.height == tray.bottom - tray.top
                      ? bounds.widget_right : TaskbarWidgetLocator::kUnknown;
  if (uia == TaskbarWidgetLocator::kNone) return static_cast<int>(10 * scale_);  // no widget: hug the far left of the taskbar
  if (uia > 0) return uia + static_cast<int>(12 * scale_);                     // real right edge of the button + spacing
  return ScanWidgetRight(tray, rebar_left);
}

// Fallback when UIA is unavailable: use the gap left of the centered icon area
// as the background reference and scan from the left for the right edge of the
// widget content.
// It can only see what has been drawn, so it slightly underestimates button
// widths.
int TaskbarLyricsWindow::ScanWidgetRight(const RECT& tray, int rebar_left) {
  const int fallback = static_cast<int>(150 * scale_);
  const int h = tray.bottom - tray.top;
  int scan = rebar_left > static_cast<int>(60 * scale_) ? rebar_left - static_cast<int>(20 * scale_)
                                                        : static_cast<int>(360 * scale_);
  scan = (std::max)(scan, static_cast<int>(80 * scale_));
  const auto px = CaptureScreen(tray.left, tray.top, scan, h);
  if (px.empty()) return fallback;
  // Background reference: average a few points from the rightmost column of the
  // scan area (right next to the centered icons, so always empty)
  int br = 0, bg = 0, bb = 0, n = 0;
  for (int y = 8; y < h - 8; y += 3) {
    const uint32_t c = px[static_cast<size_t>(y) * scan + scan - 2];
    br += (c >> 16) & 255;
    bg += (c >> 8) & 255;
    bb += c & 255;
    n++;
  }
  if (n == 0) return fallback;
  br /= n;
  bg /= n;
  bb /= n;
  int last_content = 0, gap_run = 0, widget_right = 0;
  for (int x = 0; x < scan; x++) {
    bool ink = false;
    for (int y = 6; y < h - 6; y += 2) {
      const uint32_t c = px[static_cast<size_t>(y) * scan + x];
      const int diff = std::abs(static_cast<int>((c >> 16) & 255) - br) +
                       std::abs(static_cast<int>((c >> 8) & 255) - bg) + std::abs(static_cast<int>(c & 255) - bb);
      if (diff > 44) {
        ink = true;
        break;
      }
    }
    if (ink) {
      last_content = x;
      gap_run = 0;
    } else if (++gap_run > static_cast<int>(22 * scale_) && widget_right == 0 &&
               last_content > static_cast<int>(30 * scale_)) {
      widget_right = last_content;
    }
  }
  if (widget_right == 0 && last_content > static_cast<int>(30 * scale_)) widget_right = last_content;
  return widget_right > static_cast<int>(30 * scale_) ? widget_right + static_cast<int>(20 * scale_) : fallback;
}

// Automatic colors: sample the average brightness of the area under the
// window, with hysteresis (>150 uses dark text, <112 uses light text).
void TaskbarLyricsWindow::SampleBackground() {
  RECT wr{};
  if (!GetWindowRect(lyric_, &wr)) return;
  const int w = wr.right - wr.left, h = wr.bottom - wr.top;
  if (w <= 4 || h <= 4 || wr.top < 0) return;
  const auto px = CaptureScreen(wr.left, wr.top, w, h);
  if (px.empty()) return;
  long long sum = 0;
  int n = 0;
  for (int y = 0; y < h; y += 4) {
    for (int x = 0; x < w; x += 6) {
      sum += Luma(px[static_cast<size_t>(y) * w + x]);
      n++;
    }
  }
  const int avg = static_cast<int>(sum / (std::max)(1, n));
  const bool dark = avg > 150 ? true : (avg < 112 ? false : dark_text_);
  if (dark != dark_text_) {
    dark_text_ = dark;
    frame_signature_.clear();
  }
}

// Hover detection polls the cursor directly with hysteresis (once hovered, it
// must leave a slightly larger area to count as leaving), preventing jitter on
// entry and exit.
void TaskbarLyricsWindow::UpdateHover() {
  POINT pt;
  RECT wr;
  if (!GetCursorPos(&pt) || !GetWindowRect(lyric_, &wr)) return;
  const int m = hover_ ? static_cast<int>(6 * scale_) : 0;
  // Short lyrics leave most of the window empty. Counting that too made the
  // controls pop up next to them, for example where they had been before they
  // were moved (issue #57).
  const LONG right = (std::min)(wr.right, wr.left + content_width_);
  const bool inside = pt.x >= wr.left - m && pt.x < right + m && pt.y >= wr.top - m && pt.y < wr.bottom + m;
  Button button = Button::kNone;
  if (inside && control_active_) {
    const POINT local{pt.x - wr.left, pt.y - wr.top};
    if (PointIn(layout_.previous, local)) {
      button = Button::kPrevious;
    } else if (PointIn(layout_.play, local)) {
      button = Button::kPlay;
    } else if (PointIn(layout_.next, local)) {
      button = Button::kNext;
    }
  }
  if (inside != hover_ || button != hovered_button_) {
    hover_ = inside;
    hovered_button_ = button;
    frame_signature_.clear();
  }
}

// ================= Painting =================

void TaskbarLyricsWindow::Render() {
  const int w = width_, h = height_;
  if (w <= 0 || h <= 0) return;
  // The icon has no room for the buttons; clicking it opens the app
  const bool control = !compact_ && (hover_ || lines_.empty());
  karaoke_running_ = false;
  if (control != control_active_) {
    control_active_ = control;
    frame_signature_.clear();
  }
  const Gdiplus::Color color = TextColor();
  const std::wstring style_sig = std::to_wstring(color.GetValue()) + L"|" + std::to_wstring(style_.opacity) + L"|" +
                                 std::to_wstring(style_.font_scale) + L"|" +
                                 std::to_wstring(style_.particle_density) + L"," +
                                 std::to_wstring(static_cast<int>(style_.particle_kind)) + L"|" +
                                 std::to_wstring(w) + L"x" + std::to_wstring(h);

  std::wstring previous, current, next, current_trans;
  TaskbarLyricsPainter::Karaoke karaoke{nullptr, -1, 0.0f};
  float eased = 1;
  bool particles = false;
  std::vector<taskbar_lyrics::Word> words_in_turn;
  std::optional<ParticlePace> pace;
  std::wstring signature;
  if (compact_) {
    display_index_ = -2;
    signature = L"I|" + std::wstring(art_ ? L"1" : L"0") + L"|" + (hover_ ? L"1" : L"0") + L"|" + style_sig;
  } else if (control) {
    signature = L"C|" + title_ + L"|" + artist_ + L"|" + (playing_ ? L"1" : L"0") + L"|" +
                (mute_button_ ? L"M" : L"P") + (muted_ ? L"1" : L"0") + L"|" + (art_ ? L"1" : L"0") +
                L"|" + std::to_wstring(static_cast<int>(hovered_button_)) + L"|" + style_sig;
  } else {
    // The last line whose start time <= current progress (lead included); -1
    // before the first line
    const int64_t pos = PositionMs() + kLeadMs;
    int lo = 0, hi = static_cast<int>(lines_.size()) - 1, index = -1;
    while (lo <= hi) {
      const int mid = (lo + hi) / 2;
      if (lines_[mid].start_ms <= pos) {
        index = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    const ULONGLONG now = GetTickCount64();
    if (index != display_index_) {
      // First entry (just changed track / just switched back from the control bar):
      // no animation, rest on the current line directly
      anim_start_ = display_index_ == -2 ? 0 : now;
      display_index_ = index;
    }
    const float p = (std::min)(1.0f, static_cast<float>(now - anim_start_) / static_cast<float>(kAnimMs));
    eased = 1 - std::pow(1 - p, 3.0f);  // easeOutCubic
    if (index < 0) {
      current = L"\u266A " + title_ + (artist_.empty() ? L"" : L" \u2014 " + artist_);
    } else {
      current = lines_[index].text.empty() ? L"\u266A \u266A \u266A" : lines_[index].text;
      current_trans = lines_[index].translation;
      if (index > 0) previous = lines_[index - 1].text;
      if (style_.particle_density > 0) {
        words_in_turn = ParticlePace::InTurn(lines_[index].words);
        pace.emplace(words_in_turn, lines_[index].text);
      }
      const auto& words = pace ? words_in_turn : lines_[index].words;
      if (!words.empty() && !lines_[index].text.empty()) {
        // Word-by-word sweep progress (same as in the app): the last word that has
        // started; while it is still being sung it advances in proportion to time,
        // and in the gap between words it rests at the end of the previous word
        const int64_t now_ms = PositionMs();
        const int64_t sung_ms = pace ? pace->TextMs(now_ms) : now_ms;
        karaoke.words = &words;
        bool running = false;
        for (size_t i = 0; i < words.size(); i++) {
          const auto& word = words[i];
          if (sung_ms < word.start_ms) {
            running = word.start_ms - sung_ms <= kKaraokeWakeMs;
            break;
          }
          karaoke.index = static_cast<int>(i);
          if (sung_ms < word.end_ms) {
            karaoke.fraction =
                static_cast<float>(sung_ms - word.start_ms) / static_cast<float>(word.end_ms - word.start_ms);
            running = true;
            break;
          }
          karaoke.fraction = 1;
        }
        // Lift: each word advances by its own time; keep the sweep frame rate while
        // any word is still moving
        karaoke_lifts_.resize(words.size());
        bool floating = false;
        for (size_t i = 0; i < words.size(); i++) {
          const float lift = FloatProgress(now_ms, words[i]);
          karaoke_lifts_[i] = lift;
          if (lift > 0 && lift < 1) floating = true;
          // Also switch to the sweep frame rate early when the next word is about to
          // start lifting (lead included)
          if (lift <= 0 && words[i].start_ms - kFloatLeadMs - now_ms <= kKaraokeWakeMs &&
              words[i].start_ms - kFloatLeadMs >= now_ms) {
            floating = true;
          }
        }
        karaoke.lifts = &karaoke_lifts_;
        karaoke.now_ms = now_ms;
        karaoke.particle_density = style_.particle_density;
        karaoke.particle_kind = style_.particle_kind;
        karaoke.pace = pace ? &*pace : nullptr;
        particles = pace &&
                    std::any_of(words.begin(), words.end(), [now_ms](const taskbar_lyrics::Word& word) {
                      return now_ms > word.start_ms - ParticlePace::kLeadMs - kKaraokeWakeMs &&
                             now_ms < word.end_ms + ParticlePace::kCoolMs;
                    });
        karaoke_running_ = (running || floating || particles) && playing_;
      }
    }
    if (index + 1 < static_cast<int>(lines_.size())) next = lines_[index + 1].text;
    // Push every frame during animation; at rest, skip when nothing changed
    if (p >= 1) {
      signature = L"L|" + current + L"|" + current_trans + L"|" + next + L"|" + style_sig;
      if (karaoke.words) {
        signature += L"|K" + std::to_wstring(karaoke.index) + L":" +
                     std::to_wstring(std::lround(karaoke.fraction * kKaraokeSteps)) + L"|F";
        for (float lift : karaoke_lifts_) {
          signature += std::to_wstring(std::lround(lift * kFloatSteps)) + L",";
        }
        // They move even where the sweep hardly does, in a long held word
        if (particles) signature += L"|P" + std::to_wstring(karaoke.now_ms / kKaraokeFrameMs);
      }
    }
  }
  if (!signature.empty() && signature == frame_signature_) return;
  frame_signature_ = signature;

  if (!EnsureSurface(w, h)) return;
  Gdiplus::Bitmap bitmap(w, h, w * 4, PixelFormat32bppPARGB, static_cast<BYTE*>(surface_bits_));
  Gdiplus::Graphics g(&bitmap);
  g.Clear(Gdiplus::Color(0, 0, 0, 0));
  g.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAlias);
  g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
  g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
  const TaskbarLyricsPainter::Canvas canvas{&g, w, h, scale_, color, style_.opacity,
                                                style_.font_scale / 100.0};
  int end = w;
  if (compact_) {
    painter_->PaintIcon(canvas, art_.get(), hover_);
  } else if (control) {
    layout_ = painter_->PaintControl(canvas, title_.empty() ? L"Flutify" : title_, artist_, art_.get(), playing_,
                                     hovered_button_, mute_button_, muted_);
    end = layout_.next.X + layout_.next.Width + static_cast<int>(8 * scale_);
  } else {
    end = (std::max)(static_cast<int>(60 * scale_),
                     painter_->PaintLyrics(canvas, previous, current, next, current_trans, eased, karaoke));
  }
  content_width_ = (std::min)(end, w);
  // A layered window hit-tests per pixel: alpha 1 behind the content takes the
  // mouse between the letters too, and the empty rest lets it through to the
  // taskbar
  g.Flush(Gdiplus::FlushIntentionSync);
  auto* pixels = static_cast<uint32_t*>(surface_bits_);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < content_width_; x++) {
      uint32_t& pixel = pixels[static_cast<size_t>(y) * w + x];
      if ((pixel >> 24) == 0) pixel = 0x01000000;
    }
  }
  Push();
}

bool TaskbarLyricsWindow::EnsureSurface(int width, int height) {
  if (surface_dc_ && width == surface_width_ && height == surface_height_) return true;
  if (surface_dc_) {
    SelectObject(surface_dc_, surface_old_);
    DeleteObject(surface_bitmap_);
    DeleteDC(surface_dc_);
    surface_dc_ = nullptr;
  }
  BITMAPINFO info{};
  info.bmiHeader.biSize = sizeof(info.bmiHeader);
  info.bmiHeader.biWidth = width;
  info.bmiHeader.biHeight = -height;  // top-down, matching GDI+ row order
  info.bmiHeader.biPlanes = 1;
  info.bmiHeader.biBitCount = 32;
  HDC screen = GetDC(nullptr);
  surface_bitmap_ = CreateDIBSection(screen, &info, DIB_RGB_COLORS, &surface_bits_, nullptr, 0);
  surface_dc_ = surface_bitmap_ ? CreateCompatibleDC(screen) : nullptr;
  ReleaseDC(nullptr, screen);
  if (!surface_dc_) {
    if (surface_bitmap_) DeleteObject(surface_bitmap_);
    surface_bitmap_ = nullptr;
    return false;
  }
  surface_old_ = SelectObject(surface_dc_, surface_bitmap_);
  surface_width_ = width;
  surface_height_ = height;
  return true;
}

void TaskbarLyricsWindow::Push() {
  if (!lyric_) return;
  HDC screen = GetDC(nullptr);
  SIZE size{surface_width_, surface_height_};
  POINT source{0, 0};
  BLENDFUNCTION blend{AC_SRC_OVER, 0, 255, AC_SRC_ALPHA};
  UpdateLayeredWindow(lyric_, screen, nullptr, &size, surface_dc_, &source, 0, &blend, ULW_ALPHA);
  ReleaseDC(nullptr, screen);
}
