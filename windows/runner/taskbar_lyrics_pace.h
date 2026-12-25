#ifndef RUNNER_TASKBAR_LYRICS_PACE_H_
#define RUNNER_TASKBAR_LYRICS_PACE_H_

#include <algorithm>
#include <cstdint>
#include <string>
#include <utility>
#include <vector>

#include "taskbar_lyrics_state.h"

// How fast a line is sung, which keeps its particles close to the voice; the
// same as ParticlePace in the app.
//
// Particles come a moment before the voice and the text becomes solid a moment
// after it. As plain amounts of time these would cover a whole line of fast
// rap, so both are also limited in distance.
class ParticlePace {
 public:
  static constexpr int64_t kLeadMs = 300;
  static constexpr int64_t kLagMs = 220;
  // How long before and after a word there can be particles
  static constexpr int64_t kCoolMs = kLagMs + 180;

  // The words of a line, one after another: some lyrics have words that go on
  // after the next one has started, but the voice has moved on by then. The last
  // word of such a line can't be trusted either, and gets no longer than the
  // longest one before it.
  static std::vector<taskbar_lyrics::Word> InTurn(std::vector<taskbar_lyrics::Word> words) {
    size_t overlaps = 0;
    int64_t longest = 0;
    for (size_t i = 0; i + 1 < words.size(); i++) {
      auto& word = words[i];
      const int64_t next_ms = words[i + 1].start_ms;
      if (next_ms > word.start_ms && next_ms < word.end_ms) {
        word.end_ms = next_ms;
        overlaps++;
      }
      longest = (std::max)(longest, word.end_ms - word.start_ms);
    }
    if (overlaps * 2 > words.size()) {
      words.back().end_ms = (std::min)(words.back().end_ms, words.back().start_ms + longest);
    }
    return words;
  }

  // [words] have to be in turn.
  ParticlePace(const std::vector<taskbar_lyrics::Word>& words, const std::wstring& line) : words_(words) {
    widths_.reserve(words.size());
    for (const auto& word : words) {
      double width = 0;
      const auto size = static_cast<int>(line.size());
      for (int i = (std::max)(0, word.begin); i < (std::min)(size, word.end); i++) {
        // About one em for a Han character or kana, half for a letter
        width += line[static_cast<size_t>(i)] >= 0x2E80 ? 1.0 : 0.55;
      }
      widths_.push_back(width);
    }
  }

  // The time up to which the text is solid at [ms]. It catches up with the
  // voice towards the end of the line, which is finished when the next one
  // takes over.
  int64_t TextMs(int64_t ms) const {
    if (words_.empty()) return ms;
    const double share =
        (std::clamp)(static_cast<double>(words_.back().end_ms - ms) / (2.0 * static_cast<double>(kLagMs)), 0.0, 1.0);
    if (share <= 0) return ms;
    return static_cast<int64_t>(Before(ms, 0.45 * share, static_cast<double>(kLagMs) * share) + 0.5);
  }

  // How long before the voice is there, at [ms], particles start to gather.
  double LeadMs(int64_t ms) const {
    return (std::clamp)(static_cast<double>(ms) - Before(ms, 0.9, static_cast<double>(kLeadMs)), 90.0,
                        static_cast<double>(kLeadMs));
  }

 private:
  // How far the voice has come at [ms], in em
  double SungAt(double ms) const {
    double sung = 0;
    for (size_t i = 0; i < words_.size(); i++) {
      const auto start = static_cast<double>(words_[i].start_ms), end = static_cast<double>(words_[i].end_ms);
      if (ms <= start) break;
      sung += ms >= end ? widths_[i] : widths_[i] * (ms - start) / (end - start);
    }
    return sung;
  }

  // When the voice was [em] behind where it is at [ms], but at most [limit]
  // milliseconds before that
  double Before(int64_t ms, double em, double limit) const {
    double high = static_cast<double>(ms);
    const double target = SungAt(high) - em;
    double low = high - limit;
    if (SungAt(low) >= target) return low;
    for (int i = 0; i < 9; i++) {
      const double middle = (low + high) / 2;
      (SungAt(middle) < target ? low : high) = middle;
    }
    return high;
  }

  const std::vector<taskbar_lyrics::Word>& words_;
  std::vector<double> widths_;
};

#endif  // RUNNER_TASKBAR_LYRICS_PACE_H_
