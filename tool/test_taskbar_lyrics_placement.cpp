// Checks where the taskbar lyrics go (windows/runner/taskbar_lyrics_placement.h).
// No Windows needed: c++ -std=c++17 tool/test_taskbar_lyrics_placement.cpp -o /tmp/t && /tmp/t
#include "../windows/runner/taskbar_lyrics_placement.h"

#include <cstdio>
#include <cstdlib>
#include <random>

using taskbar_lyrics::Placement;
using taskbar_lyrics::PlacementLimits;
using taskbar_lyrics::PlaceOnTaskbar;
using taskbar_lyrics::Span;

namespace {

const PlacementLimits kLimits{2560, 12, 140, 42, 4};

void Check(bool ok, const char* what) {
  if (ok) return;
  std::printf("FAILED: %s\n", what);
  std::exit(1);
}

bool Is(const Placement& p, int x, int width, bool compact) {
  return p.x == x && p.width == width && p.compact == compact;
}

}  // namespace

int main() {
  const Span tray{2360, 2560};
  Check(Is(PlaceOnTaskbar({1800, 2300}, {{0, 500}, tray}, kLimits), 1800, 500, false), "room: stays");
  Check(Is(PlaceOnTaskbar({400, 900}, {{0, 500}, tray}, kLimits), 512, 500, false), "slides off a button");
  Check(Is(PlaceOnTaskbar({1600, 2300}, {{0, 2000}, tray}, kLimits), 2012, 336, false), "gets narrower");
  Check(Is(PlaceOnTaskbar({1600, 2300}, {{0, 2300}, tray}, kLimits), 2304, 42, true), "shrinks to an icon");
  Check(PlaceOnTaskbar({1600, 2300}, {{0, 2340}, tray}, kLimits).width == 0, "hides without any room");
  Check(Is(PlaceOnTaskbar({-800, -300}, {{900, 1500}, tray}, kLimits), 0, 500, false), "stays on the taskbar");

  std::mt19937 random(1);
  for (int i = 0; i < 200000; i++) {
    std::vector<Span> buttons;
    for (int n = random() % 12; n > 0; n--) {
      const int left = random() % 2560;
      buttons.push_back({left, (std::min)(2560, left + static_cast<int>(random() % 400))});
    }
    const int left = static_cast<int>(random() % 5000) - 1200;
    const auto place = PlaceOnTaskbar({left, left + static_cast<int>(random() % 900)}, buttons, kLimits);
    if (place.width == 0) continue;
    Check(place.x >= 0 && place.x + place.width <= 2560, "inside the taskbar");
    Check(place.compact ? place.width == 42 : place.width >= 140, "readable or an icon");
    for (const Span& button : buttons) {
      if (button.width() <= 0) continue;
      Check(place.x >= button.right || place.x + place.width <= button.left, "covers no button");
    }
  }
  std::puts("ok");
}
