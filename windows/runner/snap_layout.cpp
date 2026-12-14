#include "snap_layout.h"

#include <flutter/standard_method_codec.h>
#include <windowsx.h>

namespace {

using flutter::EncodableMap;
using flutter::EncodableValue;

constexpr wchar_t kInstanceProp[] = L"FlutifySnapLayout";

double GetDouble(const EncodableMap& map, const char* key) {
  auto it = map.find(EncodableValue(key));
  if (it == map.end()) return 0;
  if (auto value = std::get_if<double>(&it->second)) return *value;
  if (auto value = std::get_if<int32_t>(&it->second)) return *value;
  if (auto value = std::get_if<int64_t>(&it->second)) return static_cast<double>(*value);
  return 0;
}

}  // namespace

SnapLayout::SnapLayout(HWND top_level, HWND flutter_view, flutter::BinaryMessenger* messenger)
    : top_level_(top_level), view_(flutter_view) {
  channel_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "flutify/window", &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() != "setMaximizeButton") {
      result->NotImplemented();
      return;
    }
    const auto* args = std::get_if<EncodableMap>(call.arguments());
    has_button_ = args != nullptr;
    if (args) {
      left_ = GetDouble(*args, "left");
      top_ = GetDouble(*args, "top");
      width_ = GetDouble(*args, "width");
      height_ = GetDouble(*args, "height");
    } else {
      SetState(false, false);
    }
    result->Success();
  });

  // Subclass the Flutter view window: change only WM_NCHITTEST and pass
  // everything else through unchanged
  SetProp(view_, kInstanceProp, this);
  view_proc_ = reinterpret_cast<WNDPROC>(
      SetWindowLongPtr(view_, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(&SnapLayout::ViewProc)));
}

SnapLayout::~SnapLayout() {
  if (IsWindow(view_) && view_proc_) {
    SetWindowLongPtr(view_, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(view_proc_));
    RemoveProp(view_, kInstanceProp);
  }
  channel_->SetMethodCallHandler(nullptr);
}

LRESULT CALLBACK SnapLayout::ViewProc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
  auto* self = static_cast<SnapLayout*>(GetProp(hwnd, kInstanceProp));
  if (!self) return DefWindowProc(hwnd, message, wparam, lparam);
  if (message == WM_NCHITTEST) {
    POINT pt{GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
    // Let the top-level window decide (HTTRANSPARENT only passes through to
    // windows on the same thread)
    if (self->HitTest(pt)) return HTTRANSPARENT;
  }
  return CallWindowProc(self->view_proc_, hwnd, message, wparam, lparam);
}

bool SnapLayout::HitTest(POINT screen) const {
  if (!has_button_ || width_ <= 0 || height_ <= 0) return false;
  POINT pt = screen;
  if (!ScreenToClient(view_, &pt)) return false;
  const double scale = GetDpiForWindow(view_) / 96.0;
  const double x = pt.x / scale;
  const double y = pt.y / scale;
  return x >= left_ && x < left_ + width_ && y >= top_ && y < top_ + height_;
}

void SnapLayout::SetState(bool hovered, bool pressed) {
  if (hovered == hovered_ && pressed == pressed_) return;
  hovered_ = hovered;
  pressed_ = pressed;
  channel_->InvokeMethod("maximizeButtonState",
                         std::make_unique<EncodableValue>(EncodableMap{
                             {EncodableValue("hovered"), EncodableValue(hovered)},
                             {EncodableValue("pressed"), EncodableValue(pressed)},
                         }));
}

std::optional<LRESULT> SnapLayout::HandleTopLevel(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
  switch (message) {
    case WM_NCHITTEST: {
      POINT pt{GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
      if (HitTest(pt)) return HTMAXBUTTON;
      break;
    }
    case WM_NCMOUSEMOVE:
      if (wparam == HTMAXBUTTON) {
        if (!hovered_) {
          // WM_NCMOUSELEAVE arrives when leaving a non-client-area button
          TRACKMOUSEEVENT track{sizeof(TRACKMOUSEEVENT), TME_LEAVE | TME_NONCLIENT, hwnd, 0};
          TrackMouseEvent(&track);
        }
        SetState(true, pressed_);
        return 0;
      }
      SetState(false, false);
      break;
    case WM_NCMOUSELEAVE:
      SetState(false, false);
      break;
    case WM_NCLBUTTONDOWN:
    case WM_NCLBUTTONDBLCLK:
      if (wparam == HTMAXBUTTON) {
        // Don't pass it to DefWindowProc: that would enter the classic caption button
        // tracking loop
        SetState(true, true);
        return 0;
      }
      break;
    case WM_NCLBUTTONUP:
      if (wparam == HTMAXBUTTON) {
        const bool click = pressed_;
        SetState(true, false);
        if (click) channel_->InvokeMethod("maximizeButtonClick", nullptr);
        return 0;
      }
      break;
  }
  return std::nullopt;
}
