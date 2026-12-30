#ifndef RUNNER_TASKBAR_LYRICS_PLACEMENT_H_
#define RUNNER_TASKBAR_LYRICS_PLACEMENT_H_

#include <algorithm>
#include <cstdlib>
#include <vector>

// Where the lyrics go on the taskbar, so that they never cover a button.
// Kept free of Windows calls: it only works on horizontal ranges, in physical
// pixels from the left edge of the taskbar.
namespace taskbar_lyrics {

struct Span {
  int left = 0;
  int right = 0;
  int width() const { return right - left; }
};

struct Placement {
  int x = 0;
  // 0 = no room at all, hide
  int width = 0;
  // Only room for a small icon instead of the lyrics
  bool compact = false;
};

struct PlacementLimits {
  int taskbar_width = 0;
  int gap = 0;          // kept free next to a button
  int min_width = 0;    // narrower lyrics can't be read
  int icon_width = 0;
  int icon_gap = 0;     // the icon may stand closer to the buttons
};

// The free ranges of the taskbar, [gap] away from everything [occupied].
inline std::vector<Span> FreeSpans(std::vector<Span> occupied, int taskbar_width, int gap) {
  std::sort(occupied.begin(), occupied.end(), [](const Span& a, const Span& b) { return a.left < b.left; });
  std::vector<Span> free;
  int from = 0;
  for (const Span& span : occupied) {
    if (span.width() <= 0) continue;
    if (span.left - gap > from) free.push_back({from, span.left - gap});
    from = (std::max)(from, span.right + gap);
  }
  if (taskbar_width > from) free.push_back({from, taskbar_width});
  return free;
}

// Fits [wanted] into the free ranges: it slides off the buttons first, and
// where the range is too small for it, it gets narrower. When no range can hold
// readable lyrics, a small icon takes the nearest place it fits; without even
// that, the width is 0.
inline Placement PlaceOnTaskbar(const Span& wanted, const std::vector<Span>& occupied, const PlacementLimits& limits) {
  const int wanted_width = (std::max)(wanted.width(), limits.min_width);
  Placement best;
  int best_score = 0;
  for (const Span& free : FreeSpans(occupied, limits.taskbar_width, limits.gap)) {
    if (free.width() < limits.min_width) continue;
    const int width = (std::min)(wanted_width, free.width());
    const int x = (std::max)(free.left, (std::min)(wanted.left, free.right - width));
    // Wide enough and close to where it was wanted
    const int score = width * 2 - std::abs(x - wanted.left);
    if (best.width == 0 || score > best_score) {
      best = {x, width, false};
      best_score = score;
    }
  }
  if (best.width > 0) return best;
  const int center = (wanted.left + wanted.right) / 2;
  int best_distance = 0;
  for (const Span& free : FreeSpans(occupied, limits.taskbar_width, limits.icon_gap)) {
    if (free.width() < limits.icon_width) continue;
    const int x = (std::max)(free.left, (std::min)(center - limits.icon_width / 2, free.right - limits.icon_width));
    const int distance = std::abs(x + limits.icon_width / 2 - center);
    if (best.width == 0 || distance < best_distance) {
      best = {x, limits.icon_width, true};
      best_distance = distance;
    }
  }
  return best;
}

}  // namespace taskbar_lyrics

#endif  // RUNNER_TASKBAR_LYRICS_PLACEMENT_H_
