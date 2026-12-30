#include "taskbar_lyrics_painter.h"

#include <algorithm>
#include <cmath>
#include <memory>
#include <utility>
#include <vector>

using Gdiplus::Color;
using Gdiplus::Font;
using Gdiplus::FontFamily;
using Gdiplus::Graphics;
using Gdiplus::GraphicsPath;
using Gdiplus::PointF;
using Gdiplus::Rect;
using Gdiplus::RectF;
using Gdiplus::SolidBrush;

namespace {

// Points → pixels (the canvas is at 96 DPI; scaling is already in scale).
constexpr double kPointToPixel = 96.0 / 72.0;

// Long lines shrink to at most 72%; if they still don't fit, they wrap.
constexpr float kMinScale = 0.72f;

// Lyrics font size (points, times the taskbar scale): current line / next
// line.
constexpr double kBigPt = 10.5;
constexpr double kSmallPt = 7.7;

// Word-by-word sweep: opacity of the unsung part of the current line (0 ~ 255;
// the sung part keeps the line's normal brightness).
// Matches the next line's brightness (140 in DrawFilmLine), so nothing jumps
// when the line slides up from the next-line slot on a line change.
constexpr int kUnsungAlpha = 140;

// Height of the per-word lift and feather width of the sweep edge (logical
// pixels, times the taskbar scale and lyrics font scale).
// The taskbar text is small, so the lift is a bit smaller than on the in-app
// player screen (2dp) but proportionally more visible; the feather is about
// one character wide.
constexpr double kLiftDip = 1.5;
constexpr double kFeatherDip = 12.0;

// One GDI+ MeasureCharacterRanges call measures at most 32 ranges.
constexpr int kMaxMeasureRanges = 32;

std::wstring FontPath(const wchar_t* file) {
  wchar_t exe[MAX_PATH];
  const DWORD length = GetModuleFileNameW(nullptr, exe, MAX_PATH);
  std::wstring dir(exe, length);
  dir = dir.substr(0, dir.find_last_of(L"\\/") + 1);
  return dir + L"data\\flutter_assets\\assets\\fonts\\MiSans\\" + file;
}

// Loads the single font family from a font file; returns null on failure.
std::unique_ptr<FontFamily> LoadFamily(Gdiplus::PrivateFontCollection* collection, const wchar_t* file) {
  if (collection->AddFontFile(FontPath(file).c_str()) != Gdiplus::Ok || collection->GetFamilyCount() < 1) {
    return nullptr;
  }
  auto family = std::make_unique<FontFamily>();
  int found = 0;
  if (collection->GetFamilies(1, family.get(), &found) != Gdiplus::Ok || found < 1) return nullptr;
  return family;
}

bool Contains(const std::wstring& text, wchar_t lo, wchar_t hi) {
  for (wchar_t c : text) {
    if (c >= lo && c <= hi) return true;
  }
  return false;
}

GraphicsPath* RoundRect(GraphicsPath* path, const RectF& r, float radius) {
  const float d = radius * 2;
  if (d <= 0) {
    path->AddRectangle(r);
    return path;
  }
  path->AddArc(r.X, r.Y, d, d, 180, 90);
  path->AddArc(r.X + r.Width - d, r.Y, d, d, 270, 90);
  path->AddArc(r.X + r.Width - d, r.Y + r.Height - d, d, d, 0, 90);
  path->AddArc(r.X, r.Y + r.Height - d, d, d, 90, 90);
  path->CloseFigure();
  return path;
}

// Right-to-left text (Hebrew / Arabic): the word-by-word sweep moves right to
// left.
bool IsRtl(const std::wstring& text) {
  return Contains(text, 0x0590, 0x08FF) || Contains(text, 0xFB1D, 0xFDFF) || Contains(text, 0xFE70, 0xFEFF);
}

// Long lines wrap onto two lines: break preferably at a space near the middle,
// or right in the middle when there are no spaces (Chinese / Japanese).
// [a_offset] / [b_offset]: where the two halves start in [source] (the
// word-by-word sweep uses them to split words between the two rows).
void SplitTwo(const std::wstring& source, std::wstring* a, std::wstring* b, size_t* a_offset, size_t* b_offset) {
  const size_t first = source.find_first_not_of(L' ');
  const size_t last = source.find_last_not_of(L' ');
  const std::wstring s = first == std::wstring::npos ? L"" : source.substr(first, last - first + 1);
  const size_t base = first == std::wstring::npos ? 0 : first;
  const size_t mid = s.size() / 2;
  size_t best = std::wstring::npos;
  for (size_t off = 0; off < s.size() / 2; off++) {
    if (mid >= off && mid - off > 0 && s[mid - off] == L' ') {
      best = mid - off;
      break;
    }
    if (mid + off < s.size() && s[mid + off] == L' ') {
      best = mid + off;
      break;
    }
  }
  if (best == std::wstring::npos) best = mid;
  *a = s.substr(0, best);
  *b = s.substr(best);
  size_t skipped = 0;
  while (!b->empty() && b->front() == L' ') {
    b->erase(b->begin());
    skipped++;
  }
  *a_offset = base;
  *b_offset = base + best + skipped;
}

}  // namespace

TaskbarLyricsPainter::TaskbarLyricsPainter() {
  bold_collection_ = std::make_unique<Gdiplus::PrivateFontCollection>();
  regular_collection_ = std::make_unique<Gdiplus::PrivateFontCollection>();
  bold_family_ = LoadFamily(bold_collection_.get(), L"MiSans-Demibold.ttf");
  regular_family_ = LoadFamily(regular_collection_.get(), L"MiSans-Regular.ttf");

  text_format_ = std::make_unique<Gdiplus::StringFormat>();
  text_format_->SetAlignment(Gdiplus::StringAlignmentNear);
  text_format_->SetLineAlignment(Gdiplus::StringAlignmentCenter);
  text_format_->SetFormatFlags(Gdiplus::StringFormatFlagsNoWrap);
  text_format_->SetTrimming(Gdiplus::StringTrimmingEllipsisCharacter);
}

// Fonts must be released before font families, and font families before the
// font collection
TaskbarLyricsPainter::~TaskbarLyricsPainter() {
  // The width cache is keyed by Font* address, so it lives and dies with the
  // font cache
  widths_.clear();
  ranges_.clear();
  points_.clear();
  fonts_.clear();
  system_families_.clear();
  bold_family_.reset();
  regular_family_.reset();
}

const FontFamily* TaskbarLyricsPainter::SystemFamily(const wchar_t* name) {
  auto it = system_families_.find(name);
  if (it != system_families_.end()) return it->second.get();
  auto family = std::make_unique<FontFamily>(name);
  const FontFamily* result = family->GetLastStatus() == Gdiplus::Ok ? family.get() : nullptr;
  system_families_[name] = result ? std::move(family) : nullptr;
  return result;
}

const FontFamily* TaskbarLyricsPainter::FamilyFor(const std::wstring& text, bool bold) {
  // GDI+ does no glyph fallback for private fonts: text MiSans lacks switches
  // straight to a system font that covers it
  const wchar_t* fallback = nullptr;
  if (Contains(text, 0xAC00, 0xD7AF) || Contains(text, 0x1100, 0x11FF) || Contains(text, 0x3130, 0x318F)) {
    fallback = L"Malgun Gothic";
  } else if (Contains(text, 0x0E00, 0x0E7F)) {
    fallback = L"Leelawadee UI";
  } else if (Contains(text, 0x0590, 0x06FF) || Contains(text, 0x0750, 0x077F)) {
    fallback = L"Segoe UI";
  }
  if (fallback) {
    if (const FontFamily* family = SystemFamily(fallback)) return family;
  }
  const FontFamily* own = bold ? bold_family_.get() : regular_family_.get();
  if (own) return own;
  if (const FontFamily* family = SystemFamily(L"Microsoft YaHei UI")) return family;
  return FontFamily::GenericSansSerif();
}

Font* TaskbarLyricsPainter::FontFor(const std::wstring& text, double points, bool bold) {
  const FontFamily* family = FamilyFor(text, bold);
  // The font size, rounded to 0.25pt, is the cache key, so the cache does not
  // grow without bound while the size changes continuously during animation
  const int quarter = static_cast<int>(std::lround(points * 4));
  const auto key = std::make_tuple(family, quarter, bold);
  auto it = fonts_.find(key);
  if (it != fonts_.end()) return it->second.get();
  // The private MiSans Demibold is already a bold weight; system fonts use the
  // Bold style
  const bool own = family == bold_family_.get() || family == regular_family_.get();
  const int style = bold && !own ? Gdiplus::FontStyleBold : Gdiplus::FontStyleRegular;
  auto font = std::make_unique<Font>(family, static_cast<Gdiplus::REAL>(quarter / 4.0 * kPointToPixel), style,
                                     Gdiplus::UnitPixel);
  Font* result = font.get();
  // No eviction here: the caller may still hold a Font* fetched earlier this
  // round (such as ofont in the bilingual branch), and clearing would leave it
  // dangling.
  // Eviction happens only in TrimCaches() at the start of each paint round
  fonts_[key] = std::move(font);
  return result;
}

float TaskbarLyricsPainter::MeasureWidth(Graphics* g, const std::wstring& text, Font* font) {
  if (text.empty()) return 0;
  const std::wstring key = std::to_wstring(reinterpret_cast<uintptr_t>(font)) + L"|" + text;
  auto it = widths_.find(key);
  if (it != widths_.end()) return it->second;
  RectF box;
  g->MeasureString(text.c_str(), static_cast<INT>(text.size()), font, PointF(0, 0), &box);
  widths_[key] = box.Width;
  return box.Width;
}

void TaskbarLyricsPainter::DrawText(const Canvas& canvas, const std::wstring& text, Font* font, const RectF& rect,
                                    int alpha) {
  alpha = alpha * canvas.opacity / 100;
  if (text.empty() || alpha <= 2) return;
  SolidBrush brush(Color(static_cast<BYTE>((std::min)(alpha, 255)), canvas.color.GetR(), canvas.color.GetG(),
                         canvas.color.GetB()));
  canvas.graphics->DrawString(text.c_str(), static_cast<INT>(text.size()), font, rect, text_format_.get(), &brush);
}

// Called at the start of each paint round, before any Font* is taken: evicts
// the font and width caches together.
// The width cache is keyed by Font* address, and a freed font's address may be
// reused by a new font, so both must be cleared together or stale widths would
// be hit.
void TaskbarLyricsPainter::TrimCaches() {
  if (fonts_.size() > 96 || widths_.size() > 512 || ranges_.size() > 64 || points_.size() > 24) {
    widths_.clear();
    ranges_.clear();
    points_.clear();
    fonts_.clear();
  }
}

bool TaskbarLyricsPainter::NeedsWrap(const Canvas& canvas, const std::wstring& current) {
  TrimCaches();
  return WrapNeeded(canvas, current);
}

bool TaskbarLyricsPainter::WrapNeeded(const Canvas& canvas, const std::wstring& current) {
  const float pad = static_cast<float>(8 * canvas.scale);
  const float avail = canvas.width - pad * 2;
  Font* big = FontFor(current, kBigPt * canvas.scale * canvas.font_scale, true);
  return MeasureWidth(canvas.graphics, current, big) * kMinScale > avail && current.size() > 4;
}

int TaskbarLyricsPainter::PaintLyrics(const Canvas& canvas, const std::wstring& previous,
                                      const std::wstring& current, const std::wstring& next,
                                      const std::wstring& current_translation, float progress,
                                      const Karaoke& karaoke) {
  TrimCaches();
  const bool sweep = karaoke.words && !karaoke.words->empty();
  const double big_pt = kBigPt * canvas.scale * canvas.font_scale;
  const double small_pt = kSmallPt * canvas.scale * canvas.font_scale;
  const float pad = static_cast<float>(8 * canvas.scale);
  const float avail = canvas.width - pad * 2;
  const auto end_of = [&](float text_width) {
    return static_cast<int>(std::ceil((std::min)(text_width, avail) + pad * 2));
  };

  if (!current_translation.empty()) {
    // Bilingual: original on top (large / bright), translation below (small /
    // dim), filling the full height, no scroll-up;
    // both lines shrink step by step together, and if they still don't fit they
    // are clipped with an ellipsis (DrawText's TrimmingEllipsis)
    const float top_h = canvas.height * 0.62f;
    double original_pt = big_pt * 0.95;
    double translation_pt = small_pt;
    const double floor_pt = small_pt * 0.78;
    Font* ofont = nullptr;
    Font* tfont = nullptr;
    for (;;) {
      ofont = FontFor(current, original_pt, true);
      tfont = FontFor(current_translation, translation_pt, false);
      const bool fits = MeasureWidth(canvas.graphics, current, ofont) <= avail &&
                        MeasureWidth(canvas.graphics, current_translation, tfont) <= avail;
      if (fits || original_pt <= floor_pt) break;
      original_pt -= 0.5;
      translation_pt = (std::max)(floor_pt, translation_pt - 0.25);
    }
    if (sweep) {
      DrawKaraoke(canvas, {{current, 0, ofont, ofont, RectF(pad, 0, avail, top_h), 1.0f}}, karaoke, 255,
                  kUnsungAlpha);
    } else {
      DrawText(canvas, current, ofont, RectF(pad, 0, avail, top_h), 255);
    }
    DrawText(canvas, current_translation, tfont, RectF(pad, top_h, avail, canvas.height - top_h), 185);
    return end_of((std::max)(MeasureWidth(canvas.graphics, current, ofont),
                             MeasureWidth(canvas.graphics, current_translation, tfont)));
  }

  if (WrapNeeded(canvas, current)) {
    // Wrapped onto two lines: split evenly into two halves filling the full
    // height, no scroll-up; the font shrinks step by step until both halves fit
    std::wstring a, b;
    size_t a_offset = 0, b_offset = 0;
    SplitTwo(current, &a, &b, &a_offset, &b_offset);
    double fit = big_pt;
    Font* font = FontFor(current, fit, true);
    while (fit > small_pt &&
           (MeasureWidth(canvas.graphics, a, font) > avail || MeasureWidth(canvas.graphics, b, font) > avail)) {
      fit -= 0.5;
      font = FontFor(current, fit, true);
    }
    const float half = canvas.height / 2.0f;
    const int end = end_of(
        (std::max)(MeasureWidth(canvas.graphics, a, font), MeasureWidth(canvas.graphics, b, font)));
    if (sweep) {
      DrawKaraoke(canvas,
                  {{a, static_cast<int>(a_offset), font, font, RectF(pad, 0, avail, half), 1.0f},
                   {b, static_cast<int>(b_offset), font, font, RectF(pad, half, avail, canvas.height - half), 1.0f}},
                  karaoke, 255, kUnsungAlpha);
      return end;
    }
    DrawText(canvas, a, font, RectF(pad, 0, avail, half), 255);
    DrawText(canvas, b, font, RectF(pad, half, avail, canvas.height - half), 255);
    return end;
  }

  // Shrink the current line to fit where possible, rather than truncating it
  const float width = MeasureWidth(canvas.graphics, current, FontFor(current, big_pt, true));
  const double scale = width > avail && width > 1 ? (std::max)(static_cast<double>(kMinScale), static_cast<double>(avail / width)) : 1.0;
  // Three-line film strip: previous / current / next line, shifted up one slot
  // as a whole
  const float slot = canvas.height * 0.60f;
  const float offset = slot * progress;
  DrawFilmLine(canvas, previous, 0 - offset, slot, big_pt, small_pt, 1.0);
  DrawFilmLine(canvas, current, slot - offset, slot, big_pt, small_pt, scale, sweep ? &karaoke : nullptr);
  DrawFilmLine(canvas, next, 2 * slot - offset, slot, big_pt, small_pt, 1.0);
  const float next_width = next.empty() ? 0 : MeasureWidth(canvas.graphics, next, FontFor(next, small_pt, true));
  return end_of((std::max)(static_cast<float>(width * scale), next_width));
}

// Font size and opacity depend on vertical position: higher = current line
// (large / bright), lower = next line (small / dim).
void TaskbarLyricsPainter::DrawFilmLine(const Canvas& canvas, const std::wstring& text, float top, float slot,
                                        double big_pt, double small_pt, double width_scale,
                                        const Karaoke* karaoke) {
  if (text.empty()) return;
  const float t = top / slot;  // 0 = current slot, 1 = next-line slot
  int alpha;
  double pt;
  if (t <= 0) {
    alpha = static_cast<int>(255 * (1 + t));
    pt = big_pt;
  } else if (t <= 1) {
    alpha = static_cast<int>(255 - 115 * t);
    pt = big_pt - (big_pt - small_pt) * t;
  } else {
    alpha = static_cast<int>(140 * (2 - t));
    pt = small_pt;
  }
  if (alpha <= 3) return;
  alpha = (std::clamp)(alpha, 0, 255);
  const double draw_pt = pt * (t <= 0.001f ? width_scale : 1.0);
  Font* font = FontFor(text, draw_pt, true);
  const float pad = static_cast<float>(8 * canvas.scale);
  const RectF rect(pad, top, canvas.width - pad * 2, slot);
  if (karaoke) {
    // Word positions are laid out at the font size of the resting current slot
    // (measured once per line change); while the line slides up the size changes,
    // so positions are scaled by the size ratio instead of re-laid out every
    // frame. The unsung part is never brighter than the next line, so brightness
    // stays continuous as it slides up from the next-line slot
    const double rest_pt = big_pt * width_scale;
    Font* rest = FontFor(text, rest_pt, true);
    const float x_scale = rest == font || rest_pt <= 0 ? 1.0f : static_cast<float>(draw_pt / rest_pt);
    DrawKaraoke(canvas, {{text, 0, rest, font, rect, x_scale}}, *karaoke, alpha, (std::min)(alpha, kUnsungAlpha));
    return;
  }
  Graphics* g = canvas.graphics;
  g->SetClip(RectF(0, 0, static_cast<float>(canvas.width), static_cast<float>(canvas.height)));
  DrawText(canvas, text, font, rect, alpha);
  g->ResetClip();
}

const std::vector<std::pair<float, float>>& TaskbarLyricsPainter::MeasureRanges(
    Graphics* g, const std::wstring& text, Font* font, const RectF& layout,
    const std::vector<std::pair<int, int>>& ranges) {
  std::wstring key = std::to_wstring(reinterpret_cast<uintptr_t>(font)) + L"|" +
                     std::to_wstring(std::lround(layout.Width)) + L"|" +
                     std::to_wstring(std::lround(layout.Height)) + L"|";
  for (const auto& range : ranges) {
    key += std::to_wstring(range.first) + L"," + std::to_wstring(range.second) + L";";
  }
  key += L"|" + text;
  auto it = ranges_.find(key);
  if (it != ranges_.end()) return it->second;

  std::vector<std::pair<float, float>> bounds(ranges.size(), std::make_pair(0.0f, 0.0f));
  // Same layout parameters as DrawText (no wrapping, ellipsis clipping), so the
  // measured positions match what is actually drawn
  Gdiplus::StringFormat format(text_format_.get());
  const RectF box(0, 0, layout.Width, layout.Height);
  for (size_t at = 0; at < ranges.size(); at += static_cast<size_t>(kMaxMeasureRanges)) {
    const INT count = static_cast<INT>((std::min)(ranges.size() - at, static_cast<size_t>(kMaxMeasureRanges)));
    Gdiplus::CharacterRange chars[kMaxMeasureRanges];
    for (INT k = 0; k < count; k++) {
      const auto& range = ranges[at + static_cast<size_t>(k)];
      chars[k] = Gdiplus::CharacterRange(range.first, range.second - range.first);
    }
    if (format.SetMeasurableCharacterRanges(count, chars) != Gdiplus::Ok) continue;
    Gdiplus::Region regions[kMaxMeasureRanges];
    if (g->MeasureCharacterRanges(text.c_str(), static_cast<INT>(text.size()), font, box, &format, count, regions) !=
        Gdiplus::Ok) {
      continue;
    }
    for (INT k = 0; k < count; k++) {
      RectF bound;
      if (regions[k].GetBounds(&bound, g) == Gdiplus::Ok && bound.Width > 0) {
        bounds[at + static_cast<size_t>(k)] = std::make_pair(bound.X, bound.X + bound.Width);
      }
    }
  }
  return ranges_[key] = std::move(bounds);
}

// Word-by-word sweep + lift: each row is cut horizontally into segments, each
// drawn once with non-overlapping clip regions, so nothing is drawn twice and
// thickened at the seams:
// - sung words (and the spaces / punctuation between adjacent sung words):
//   [sung_alpha], drawn at their own lift height;
// - the word being sung: a horizontal gradient easing from sung to unsung
//   brightness (feathered sweep edge, same as in the app);
// - words not yet sung but already starting to lift (the lift starts slightly
//   before the sweep): [unsung_alpha], drawn at their lift height;
// - everything else: [unsung_alpha], in place.
// Segments with the same lift height are merged into one clip region and
// drawn in one go (finished words all rest at the top), so a frame usually
// takes only a few DrawString calls.
// Each row always measures the positions of all words in the whole line
// (independent of progress, so the cache key doesn't change with progress);
// each frame only recomputes the clip regions.
void TaskbarLyricsPainter::DrawKaraoke(const Canvas& canvas, const std::vector<KaraokeRow>& rows,
                                       const Karaoke& karaoke, int sung_alpha, int unsung_alpha) {
  Graphics* g = canvas.graphics;
  const auto& words = *karaoke.words;
  const int current_word = (std::min)(karaoke.index, static_cast<int>(words.size()) - 1);
  const float fraction = (std::clamp)(karaoke.fraction, 0.0f, 1.0f);
  const float max_lift = static_cast<float>(kLiftDip * canvas.scale * canvas.font_scale);
  const float feather = static_cast<float>(kFeatherDip * canvas.scale * canvas.font_scale);
  auto lift_of = [&](int word) -> float {
    if (!karaoke.lifts || word < 0 || word >= static_cast<int>(karaoke.lifts->size())) return 0.0f;
    return (std::clamp)((*karaoke.lifts)[static_cast<size_t>(word)], 0.0f, 1.0f);
  };

  // The pieces of each word in each row (when wrapping, a Chinese / Japanese
  // word may be split across two rows), ordered by word, then by row
  struct Piece {
    size_t row;
    int word;
    float left;
    float right;
  };
  std::vector<Piece> pieces;
  for (size_t r = 0; r < rows.size(); r++) {
    const KaraokeRow& row = rows[r];
    const int row_end = row.offset + static_cast<int>(row.text.size());
    std::vector<std::pair<int, int>> ranges;
    std::vector<int> owners;
    for (size_t w = 0; w < words.size(); w++) {
      const int begin = (std::max)(words[w].begin, row.offset);
      const int end = (std::min)(words[w].end, row_end);
      if (end <= begin) continue;
      ranges.emplace_back(begin - row.offset, end - row.offset);
      owners.push_back(static_cast<int>(w));
    }
    if (ranges.empty()) continue;
    const auto& bounds = MeasureRanges(g, row.text, row.measure_font, row.rect, ranges);
    for (size_t k = 0; k < ranges.size(); k++) {
      if (bounds[k].second <= bounds[k].first) continue;  // clipped by the ellipsis
      pieces.push_back({r, owners[k], bounds[k].first * row.x_scale, bounds[k].second * row.x_scale});
    }
  }
  std::stable_sort(pieces.begin(), pieces.end(), [](const Piece& a, const Piece& b) { return a.word < b.word; });

  // The word being sung: the gradient center sweeps from half a feather width
  // before the word's start to half a feather width past its end; at progress 0
  // the whole word is unsung, at 1 it is all sung
  float partial_width = 0;
  for (const Piece& piece : pieces) {
    if (piece.word == current_word) partial_width += piece.right - piece.left;
  }
  const float sweep_edge = (partial_width + feather) * fraction - feather / 2;

  // Segments in the same row with the same brightness and lift height
  // (quantized to 1/64) are merged into one clip region
  struct Group {
    size_t row;
    bool sung;
    int lift_key;
    std::unique_ptr<Gdiplus::Region> region;
  };
  struct Sweep {
    size_t row;
    float left;
    float right;
    float edge;
    float lift;
  };
  std::vector<Group> groups;
  std::vector<Sweep> sweeps;
  std::vector<std::unique_ptr<Gdiplus::Region>> handled(rows.size());
  for (auto& region : handled) {
    region = std::make_unique<Gdiplus::Region>();
    region->MakeEmpty();
  }
  const float canvas_h = static_cast<float>(canvas.height);
  auto add_span = [&](size_t row, bool sung, float lift, float left, float right) {
    if (right <= left) return;
    const int key = static_cast<int>(std::lround(lift * 64));
    const RectF span(rows[row].rect.X + left, 0, right - left, canvas_h);
    handled[row]->Union(span);
    for (Group& group : groups) {
      if (group.row == row && group.sung == sung && group.lift_key == key) {
        group.region->Union(span);
        return;
      }
    }
    auto region = std::make_unique<Gdiplus::Region>(span);
    groups.push_back({row, sung, key, std::move(region)});
  };

  float consumed = 0;  // width of the pieces of the word being sung already passed (in word order)
  std::vector<const Piece*> previous_lit(rows.size(), nullptr);
  for (const Piece& piece : pieces) {
    const float lift = lift_of(piece.word);
    const bool rtl = IsRtl(rows[piece.row].text);
    bool lit = false;
    if (piece.word < current_word || (piece.word == current_word && fraction >= 1)) {
      add_span(piece.row, true, lift, piece.left, piece.right);
      lit = true;
    } else if (piece.word == current_word) {
      const float width = piece.right - piece.left;
      const float local = sweep_edge - consumed;  // gradient center relative to the start of the word in this piece
      consumed += width;
      const float edge = rtl ? piece.right - local : piece.left + local;
      sweeps.push_back({piece.row, piece.left, piece.right, edge, lift});
      handled[piece.row]->Union(RectF(rows[piece.row].rect.X + piece.left, 0, width, canvas_h));
      lit = local > 0;
    } else if (lift > 0) {
      add_span(piece.row, false, lift, piece.left, piece.right);
    }
    if (!lit) continue;
    // The spaces / punctuation between two adjacent sung words in the same row
    // light up too (same as the in-app sweep: the gap is crossed when the sweep
    // reaches the next word's start), following the previous word's height
    if (const Piece* before = previous_lit[piece.row]) {
      const float gap_left = (std::min)(before->right, piece.right);
      const float gap_right = (std::max)(before->left, piece.left);
      add_span(piece.row, true, lift_of(before->word), gap_left, gap_right);
    }
    previous_lit[piece.row] = &piece;
  }

  const RectF full(0, 0, static_cast<float>(canvas.width), canvas_h);
  for (size_t r = 0; r < rows.size(); r++) {
    const KaraokeRow& row = rows[r];
    for (const Group& group : groups) {
      if (group.row != r) continue;
      RectF rect = row.rect;
      rect.Y -= max_lift * static_cast<float>(group.lift_key) / 64.0f;
      g->SetClip(group.region.get(), Gdiplus::CombineModeReplace);
      DrawText(canvas, row.text, row.draw_font, rect, group.sung ? sung_alpha : unsung_alpha);
    }
    for (const Sweep& sweep : sweeps) {
      if (sweep.row != r) continue;
      RectF rect = row.rect;
      rect.Y -= max_lift * sweep.lift;
      const float left = row.rect.X + sweep.left;
      const float right = row.rect.X + sweep.right;
      g->SetClip(RectF(left, 0, right - left, canvas_h), Gdiplus::CombineModeReplace);
      DrawSweepText(canvas, row.text, row.draw_font, rect, left, right, row.rect.X + sweep.edge, feather,
                    IsRtl(row.text), sung_alpha, unsung_alpha);
    }
    // Everything else (words neither sung nor lifted yet, unlit spaces between
    // words): in place, at unsung brightness
    g->SetClip(full, Gdiplus::CombineModeReplace);
    g->ExcludeClip(handled[r].get());
    DrawText(canvas, row.text, row.draw_font, row.rect, unsung_alpha);
    g->ResetClip();
  }
  // Only for the line in its place: while it slides up it hasn't started
  if (karaoke.particle_density <= 0 || !karaoke.pace || sung_alpha < 250) return;
  std::map<int, std::pair<float, float>> widths;  // word -> total width, width of the pieces so far
  for (const Piece& piece : pieces) widths[piece.word].first += piece.right - piece.left;
  for (const Piece& piece : pieces) {
    auto& [total, before] = widths[piece.word];
    const auto& word = words[static_cast<size_t>(piece.word)];
    if (karaoke.now_ms > word.start_ms - ParticlePace::kLeadMs &&
        karaoke.now_ms < word.end_ms + ParticlePace::kCoolMs) {
      // How far the front of the soft edge has come in the whole word
      const float passed = piece.word < current_word    ? total + feather
                           : piece.word == current_word ? (total + feather) * fraction
                                                        : 0.0f;
      DrawParticles(canvas, rows[piece.row], karaoke, word, piece.left, piece.right, before, total, passed, feather,
                    max_lift * lift_of(piece.word), IsRtl(rows[piece.row].text));
    }
    before += piece.right - piece.left;
  }
}

const TaskbarLyricsPainter::Points& TaskbarLyricsPainter::PointsFor(const KaraokeRow& row, double scale) {
  const int width = static_cast<int>(std::ceil(row.rect.Width));
  const int height = static_cast<int>(std::ceil(row.rect.Height));
  const std::wstring key = std::to_wstring(reinterpret_cast<uintptr_t>(row.measure_font)) + L"|" +
                           std::to_wstring(width) + L"x" + std::to_wstring(height) + L"|" + row.text;
  auto it = points_.find(key);
  if (it != points_.end()) return it->second;
  Points& points = points_[key];
  if (width <= 0 || height <= 0) return points;

  Gdiplus::Bitmap bitmap(width, height, PixelFormat32bppPARGB);
  {
    Graphics g(&bitmap);
    g.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAlias);
    SolidBrush brush(Color(255, 255, 255, 255));
    g.DrawString(row.text.c_str(), static_cast<INT>(row.text.size()), row.measure_font,
                 RectF(0, 0, row.rect.Width, row.rect.Height), text_format_.get(), &brush);
  }
  Gdiplus::BitmapData data;
  const Rect all(0, 0, width, height);
  if (bitmap.LockBits(&all, Gdiplus::ImageLockModeRead, PixelFormat32bppPARGB, &data) != Gdiplus::Ok) return points;
  std::vector<int> ink;
  for (int y = 0; y < height; y++) {
    const auto* line = reinterpret_cast<const uint32_t*>(static_cast<const BYTE*>(data.Scan0) + y * data.Stride);
    for (int x = 0; x < width; x++) {
      if ((line[x] >> 24) > 140) ink.push_back(y * width + x);
    }
  }
  bitmap.UnlockBits(&data);
  // Shuffled the same way every time
  uint32_t seed = 2463534242u;
  for (size_t i = ink.size(); i > 1; i--) {
    seed ^= seed << 13;
    seed ^= seed >> 17;
    seed ^= seed << 5;
    std::swap(ink[i - 1], ink[seed % i]);
  }
  std::vector<uint8_t> taken(static_cast<size_t>(width) * height);
  std::vector<int> picked;
  for (const double spacing : {6.5, 3.4, 2.4, 1.7}) {
    const double distance = spacing * scale;
    const int reach = static_cast<int>(distance);
    const auto take = [&](int pixel) {
      const int px = pixel % width, py = pixel / width;
      for (int y = (std::max)(0, py - reach); y <= (std::min)(height - 1, py + reach); y++) {
        for (int x = (std::max)(0, px - reach); x <= (std::min)(width - 1, px + reach); x++) {
          if ((x - px) * (x - px) + (y - py) * (y - py) < distance * distance) taken[y * width + x] = 1;
        }
      }
    };
    std::fill(taken.begin(), taken.end(), static_cast<uint8_t>(0));
    for (const int pixel : picked) take(pixel);
    for (const int pixel : ink) {
      if (taken[pixel]) continue;
      picked.push_back(pixel);
      take(pixel);
    }
    if (points.coarse == 0) points.coarse = picked.size();
  }
  points.all.reserve(picked.size());
  for (const int pixel : picked) {
    points.all.emplace_back(static_cast<float>(pixel % width) + 0.5f, static_cast<float>(pixel / width) + 0.5f);
  }
  return points;
}

namespace {

// Fixed pseudo-random number in [0, 1) for one property of one particle.
float Random(size_t index, uint32_t property) {
  uint32_t v = static_cast<uint32_t>(index) * 374761393u + property * 668265263u;
  v = (v ^ (v >> 13)) * 1274126177u;
  return static_cast<float>((v ^ (v >> 16)) & 0xFFFF) / 65536.0f;
}

struct ParticleLook {
  Color tint;
  float amount;    // how much of the tint is mixed into the text color
  float from_x, from_y;  // where particles come from, in text heights
};

ParticleLook LookOf(taskbar_lyrics::ParticleKind kind) {
  using Kind = taskbar_lyrics::ParticleKind;
  switch (kind) {
    case Kind::kSnow:
      return {Color(255, 150, 210, 255), 0.5f, 0.05f, -0.45f};
    case Kind::kStars:
      return {Color(255, 255, 214, 90), 0.75f, 0.0f, 0.0f};
    case Kind::kPetals:
      return {Color(255, 255, 130, 170), 0.8f, 0.3f, -0.3f};
    case Kind::kBubbles:
      return {Color(255, 110, 205, 255), 0.6f, 0.0f, 0.4f};
    case Kind::kEmbers:
      return {Color(255, 255, 130, 40), 0.85f, 0.0f, 0.4f};
    case Kind::kSpecks:
      break;
  }
  return {Color(255, 255, 255, 255), 0.0f, 0.0f, 0.0f};
}

// How a shape moves; the same as in the app, where the comments are. Distances
// are in text heights, everything repeats.
struct ParticleMove {
  float alpha, size, angle, dx, dy;
};

ParticleMove MoveOf(taskbar_lyrics::ParticleKind kind, float clock, float r2, float r3, float r4) {
  using Kind = taskbar_lyrics::ParticleKind;
  static constexpr float kTurn = 6.2831853f;
  const auto round = [&](float seconds) {
    const float t = clock / seconds + r3;
    return t - std::floor(t);
  };
  const auto ends = [](float t) { return (std::min)(1.0f, 5 * (std::min)(t, 1 - t)); };
  const auto sine = [](float turns) { return std::sin(turns * kTurn); };
  switch (kind) {
    case Kind::kSnow: {
      const float t = round(1.5f + 0.5f * r2);
      return {ends(t), 0.9f + 0.2f * r4, r4 * kTurn + clock * (r2 < 0.5f ? 1.0f : -1.0f), 0.05f * sine(t + r2),
              0.34f * (t - 0.5f)};
    }
    case Kind::kStars: {
      const float flash = sine(round(0.8f + 0.5f * r2) / 2);
      return {0.35f + 0.65f * flash, 0.4f + 0.7f * flash, 0, 0, 0};
    }
    case Kind::kPetals: {
      const float t = round(1.4f + 0.5f * r2);
      const float rock = sine(2 * t + r4);
      return {ends(t), 0.9f + 0.2f * r2, (0.1f + 0.3f * (r4 - 0.5f) + 0.11f * rock) * kTurn,
              -0.26f * (t - 0.5f) + 0.05f * rock, 0.24f * (t - 0.5f)};
    }
    case Kind::kBubbles: {
      const float t = round(1.1f + 0.5f * r2);
      const float burst = (std::max)(0.0f, (t - 0.88f) / 0.12f);
      return {(std::min)(1.0f, 6 * t) * (1 - burst), 0.7f + 0.45f * t + 0.2f * burst, 0, 0.045f * sine(1.5f * t + r2),
              -0.36f * (t - 0.5f)};
    }
    case Kind::kEmbers: {
      const float t = round(0.55f + 0.3f * r2);
      return {ends(t) * (0.75f + 0.25f * sine(clock * 5 + r2)), 1.15f - 0.4f * t, 0.12f * (r4 - 0.5f) * kTurn, 0,
              -0.56f * (t - 0.5f)};
    }
    case Kind::kSpecks:
      break;
  }
  return {0.8f + 0.2f * sine(clock * (0.5f + 0.3f * r4) + r3), 0.8f + 0.4f * r2, 0, 0, 0};
}

// One particle that is more than a dot, [radius] large, with a line in
// [outline] around it that sets it off from the text.
void DrawShape(Graphics* g, taskbar_lyrics::ParticleKind kind, const Color& color, const Color& outline, float x,
               float y, float radius, float angle) {
  using Kind = taskbar_lyrics::ParticleKind;
  constexpr float kPi = 3.14159265f;
  const auto state = g->Save();
  g->TranslateTransform(x, y);
  g->RotateTransform(angle * 180 / kPi);
  g->ScaleTransform(radius, radius);
  // Lines stay visible however small the shape is
  const float thin = (std::max)(0.2f, 0.9f / radius);
  const float edge = (std::max)(0.18f, 0.8f / radius);
  const SolidBrush brush(color);
  GraphicsPath path;
  switch (kind) {
    case Kind::kSnow:
      for (int i = 0; i < 3; i++) {
        const float dx = std::sin(i * kPi / 3), dy = std::cos(i * kPi / 3);
        path.StartFigure();
        path.AddLine(-dx, -dy, dx, dy);
      }
      break;
    case Kind::kStars: {
      PointF points[8];
      for (int i = 0; i < 8; i++) {
        const float r = i % 2 == 0 ? 1.15f : 0.32f;
        points[i] = PointF(std::sin(i * kPi / 4) * r, -std::cos(i * kPi / 4) * r);
      }
      path.AddPolygon(points, 8);
      break;
    }
    case Kind::kBubbles:
      path.AddEllipse(-0.85f, -0.85f, 1.7f, 1.7f);
      break;
    case Kind::kPetals:
      // A drop with a notch at its wide end
      path.AddBezier(0.0f, 1.0f, -0.8f, 0.5f, -0.85f, -0.6f, -0.35f, -1.0f);
      path.AddLine(-0.35f, -1.0f, 0.0f, -0.5f);
      path.AddLine(0.0f, -0.5f, 0.35f, -1.0f);
      path.AddBezier(0.35f, -1.0f, 0.85f, -0.6f, 0.8f, 0.5f, 0.0f, 1.0f);
      path.CloseFigure();
      break;
    case Kind::kEmbers:
      // A spark with its tail below
      path.AddArc(-0.26f, -1.0f, 0.52f, 0.52f, 180, 180);
      path.AddLine(0.26f, -0.74f, 0.0f, 1.0f);
      path.CloseFigure();
      break;
    case Kind::kSpecks:
      g->FillEllipse(&brush, -0.8f, -0.8f, 1.6f, 1.6f);
      g->Restore(state);
      return;
  }
  const bool line = kind == Kind::kSnow || kind == Kind::kBubbles;
  Gdiplus::Pen around(outline, (line ? thin : 0) + 2 * edge);
  around.SetLineJoin(Gdiplus::LineJoinRound);
  g->DrawPath(&around, &path);
  if (line) {
    const Gdiplus::Pen pen(color, thin);
    g->DrawPath(&pen, &path);
  } else {
    g->FillPath(&brush, &path);
  }
  g->Restore(state);
}

}  // namespace

// Everything here follows from the playback position alone, like in the app:
// particles hang still while paused and follow a seek.
void TaskbarLyricsPainter::DrawParticles(const Canvas& canvas, const KaraokeRow& row, const Karaoke& karaoke,
                                         const taskbar_lyrics::Word& word, float left, float right, float before,
                                         float total, float passed, float feather, float lift, bool rtl) {
  const double scale = canvas.scale * canvas.font_scale;
  const Points& spread = PointsFor(row, scale);
  const auto& points = spread.all;
  if (points.empty() || total <= 0 || row.x_scale <= 0) return;
  const float unit = static_cast<float>(scale);
  const float text_height = 14.0f * unit;
  const size_t count = static_cast<size_t>(
      std::ceil(static_cast<double>(points.size()) * std::pow(karaoke.particle_density / 100.0, 1.15)));
  const bool dots = karaoke.particle_kind == taskbar_lyrics::ParticleKind::kSpecks;
  // Fewer of the shapes, too, but never so few that the kind is lost
  const size_t shapes = (std::min)(
      count, static_cast<size_t>(std::ceil(static_cast<double>(spread.coarse) *
                                           (0.3 + 0.7 * karaoke.particle_density / 100.0))));
  const ParticleLook look = LookOf(karaoke.particle_kind);
  // On a light taskbar the text is dark, and a light tint would vanish
  const int luma = (canvas.color.GetR() * 299 + canvas.color.GetG() * 587 + canvas.color.GetB() * 114) / 1000;
  const float shade = luma < 128 ? 0.72f : 1.0f;
  const auto mix = [&](BYTE text, BYTE tint, float amount) {
    return static_cast<BYTE>(std::lround(text + (tint * shade - text) * amount));
  };
  const float cool = 1.0f - (std::clamp)(static_cast<float>(karaoke.now_ms - word.end_ms - ParticlePace::kLagMs) /
                                             static_cast<float>(ParticlePace::kCoolMs - ParticlePace::kLagMs),
                                         0.0f, 1.0f);
  const auto lead_in = static_cast<float>(karaoke.pace->LeadMs(word.start_ms));
  const auto lead_out = static_cast<float>(karaoke.pace->LeadMs(word.end_ms));
  const float duration = static_cast<float>((std::max)(int64_t{1}, word.end_ms - word.start_ms));
  // A shape needs a few pixels to be told apart
  const float radius = dots                                                                ? 1.5f * unit
                       : karaoke.particle_kind == taskbar_lyrics::ParticleKind::kEmbers ? (std::max)(4.4f * unit, 5.4f)
                                                                                         : (std::max)(3.5f * unit, 4.4f);
  const float middle = row.rect.Height / 2;
  for (size_t i = 0; i < count; i++) {
    const float x = points[i].X * row.x_scale;
    if (x < left || x > right) continue;
    const float along = before + (rtl ? right - x : x - left);
    // How far the text has become solid here
    const float solid = (passed - along) / feather;
    if (solid >= 1) continue;
    const float r1 = Random(i, 1), r2 = Random(i, 2), r3 = Random(i, 3), r4 = Random(i, 4);
    const float lead = lead_in + (lead_out - lead_in) * along / total;
    const float age = static_cast<float>(karaoke.now_ms - word.start_ms) - along / total * duration +
                      lead * (0.6f + 0.4f * r1);
    if (age <= 0) continue;
    const float time = static_cast<float>(karaoke.now_ms % 600000) / 1000.0f;
    const bool shape = i < shapes;
    ParticleMove move{0.8f + 0.2f * std::sin(6.2832f * (time * (0.25f + 0.2f * r4) + r3)), 1, 0, 0, 0};
    if (shape) move = MoveOf(karaoke.particle_kind, time, r2, r3, r4);
    float alpha = move.alpha * cool * (shape || dots ? 1.0f : 0.6f);
    float dx = move.dx * text_height, dy = move.dy * text_height;
    const float flight = age / (lead * (0.87f + 0.47f * r2));
    if (flight < 1) {
      const float rest = (1 - flight) * (1 - flight) * (1 - flight);
      dx += rest * (look.from_x + 0.7f * (r3 - 0.5f)) * text_height;
      dy += rest * (look.from_y + 0.7f * (r4 - 0.5f)) * text_height;
      alpha *= (1 - rest) * (1 - rest);
    }
    if (solid > 0.45f) alpha *= (1 - solid) / 0.55f;
    const int opacity = static_cast<int>(std::lround(alpha * 255)) * canvas.opacity / 100;
    if (opacity <= 3) continue;
    const float amount = shape ? look.amount : look.amount * 0.5f;
    const Color color(static_cast<BYTE>(opacity), mix(canvas.color.GetR(), look.tint.GetR(), amount),
                      mix(canvas.color.GetG(), look.tint.GetG(), amount),
                      mix(canvas.color.GetB(), look.tint.GetB(), amount));
    const float px = row.rect.X + x + dx;
    const float py = row.rect.Y + middle + (points[i].Y - middle) * row.x_scale - lift + dy;
    if (shape) {
      const BYTE dark = luma < 128 ? 255 : 0;
      DrawShape(canvas.graphics, karaoke.particle_kind, color,
                Color(static_cast<BYTE>(opacity * 3 / 5), dark, dark, dark), px, py,
                radius * move.size, move.angle);
    } else {
      const float dust = (0.72f + 0.28f * r1) * unit;
      const SolidBrush brush(color);
      canvas.graphics->FillEllipse(&brush, px - dust, py - dust, dust * 2, dust * 2);
    }
  }
}

void TaskbarLyricsPainter::DrawSweepText(const Canvas& canvas, const std::wstring& text, Font* font,
                                         const RectF& rect, float left, float right, float edge, float feather,
                                         bool rtl, int sung_alpha, int unsung_alpha) {
  if (text.empty()) return;
  const int sung = (std::min)(sung_alpha * canvas.opacity / 100, 255);
  const int unsung = (std::min)(unsung_alpha * canvas.opacity / 100, 255);
  if (sung <= 2 && unsung <= 2) return;
  const float half = (std::max)(feather / 2, 0.5f);
  if (edge - half >= right || edge + half <= left) {
    // The whole gradient lies outside this piece: one brightness throughout, no
    // gradient brush needed
    // Left-to-right text: sung is left of the gradient center; for right-to-left
    // text, sung is on the right
    const bool all_sung = rtl ? edge + half <= left : edge - half >= right;
    DrawText(canvas, text, font, rect, all_sung ? sung_alpha : unsung_alpha);
    return;
  }
  // GDI+ linear gradients tile outside the brush bounds, so the brush covers the
  // whole piece (plus one feather width on each side) and interpolated colors
  // transition across [edge - half, edge + half]; everywhere else is a solid
  // color
  const float x0 = (std::min)(left, edge - half) - 1;
  const float x1 = (std::max)(right, edge + half) + 1;
  const float span = x1 - x0;
  float a = (edge - half - x0) / span;
  float b = (edge + half - x0) / span;
  a = (std::clamp)(a, 0.001f, 0.998f);
  b = (std::clamp)(b, a + 0.001f, 0.999f);
  const BYTE red = canvas.color.GetR(), green = canvas.color.GetG(), blue = canvas.color.GetB();
  const Color lit(static_cast<BYTE>(sung), red, green, blue);
  const Color dim(static_cast<BYTE>(unsung), red, green, blue);
  // Left to right: the sung part of left-to-right text is on the left; for
  // right-to-left text it is on the right
  const Color& start = rtl ? dim : lit;
  const Color& end = rtl ? lit : dim;
  Gdiplus::LinearGradientBrush brush(PointF(x0, 0), PointF(x1, 0), start, end);
  const Color colors[4] = {start, start, end, end};
  const Gdiplus::REAL positions[4] = {0.0f, a, b, 1.0f};
  brush.SetInterpolationColors(colors, positions, 4);
  canvas.graphics->DrawString(text.c_str(), static_cast<INT>(text.size()), font, rect, text_format_.get(), &brush);
}

// Cover (rounded corners, follows the overall opacity), or a note without one.
void TaskbarLyricsPainter::DrawCover(const Canvas& canvas, Gdiplus::Bitmap* art, int left, int top, int size) {
  const double sc = canvas.scale;
  Graphics* g = canvas.graphics;
  GraphicsPath clip;
  RoundRect(&clip, RectF(static_cast<float>(left), static_cast<float>(top), static_cast<float>(size),
                         static_cast<float>(size)),
            static_cast<float>(6 * sc));
  g->SetClip(&clip);
  if (art) {
    Gdiplus::ColorMatrix matrix = {{{1, 0, 0, 0, 0},
                                    {0, 1, 0, 0, 0},
                                    {0, 0, 1, 0, 0},
                                    {0, 0, 0, canvas.opacity / 100.0f, 0},
                                    {0, 0, 0, 0, 1}}};
    Gdiplus::ImageAttributes attributes;
    attributes.SetColorMatrix(&matrix);
    g->DrawImage(art, Rect(left, top, size, size), 0, 0, static_cast<INT>(art->GetWidth()),
                 static_cast<INT>(art->GetHeight()), Gdiplus::UnitPixel, &attributes);
  } else {
    SolidBrush fill(Color(static_cast<BYTE>(60 * canvas.opacity / 100), canvas.color.GetR(), canvas.color.GetG(),
                          canvas.color.GetB()));
    g->FillRectangle(&fill, left, top, size, size);
    DrawText(canvas, L"\u266A", FontFor(L"\u266A", 12 * sc, true),
             RectF(left + size * 0.3f, static_cast<float>(top), static_cast<float>(size), static_cast<float>(size)),
             200);
  }
  g->ResetClip();
}

void TaskbarLyricsPainter::PaintIcon(const Canvas& canvas, Gdiplus::Bitmap* art, bool hovered) {
  TrimCaches();
  const int side = (std::min)(canvas.width, canvas.height);
  if (hovered) {
    SolidBrush halo(Color(38, canvas.color.GetR(), canvas.color.GetG(), canvas.color.GetB()));
    GraphicsPath back;
    RoundRect(&back, RectF(0, 0, static_cast<float>(canvas.width), static_cast<float>(canvas.height)),
              static_cast<float>(6 * canvas.scale));
    canvas.graphics->FillPath(&halo, &back);
  }
  const int size = side - static_cast<int>(10 * canvas.scale);
  DrawCover(canvas, art, (canvas.width - size) / 2, (canvas.height - size) / 2, size);
}

TaskbarLyricsPainter::ControlLayout TaskbarLyricsPainter::PaintControl(const Canvas& canvas,
                                                                       const std::wstring& title,
                                                                       const std::wstring& artist,
                                                                       Gdiplus::Bitmap* art, bool playing,
                                                                       Button hovered, bool mute_button, bool muted) {
  TrimCaches();
  const double sc = canvas.scale;
  const int h = canvas.height;
  const int pad = static_cast<int>(8 * sc);
  const int gap = static_cast<int>(8 * sc);
  const int art_size = h - static_cast<int>(8 * sc);
  const int btn = static_cast<int>(h * 0.62);
  const int btn_gap = static_cast<int>(3 * sc);
  const int buttons_width = btn * 3 + btn_gap * 2;
  Graphics* g = canvas.graphics;

  Font* title_font = FontFor(title, 9.8 * sc, true);
  Font* artist_font = FontFor(artist, 7.6 * sc, false);

  // Compact left-aligned layout: text at its natural width (at most 230),
  // buttons right after it, and the rest on the right left transparent
  const float natural =
      (std::max)(MeasureWidth(g, title, title_font), MeasureWidth(g, artist, artist_font));
  int text_width = static_cast<int>((std::min)(natural + 2.0, 230 * sc));
  const int content_max = canvas.width - (pad + art_size + gap) - (gap + buttons_width + pad);
  if (text_width > content_max) text_width = (std::max)(static_cast<int>(40 * sc), content_max);

  const int ax = pad;
  DrawCover(canvas, art, ax, (h - art_size) / 2, art_size);

  // Two lines of text: track title (bright) / artist (dim)
  const int tx = ax + art_size + gap;
  const int line1 = static_cast<int>(h * 0.54);
  DrawText(canvas, title, title_font,
           RectF(static_cast<float>(tx), (h - line1 - static_cast<int>(h * 0.34)) / 2.0f + 1,
                 static_cast<float>(text_width), static_cast<float>(line1)),
           255);
  DrawText(canvas, artist, artist_font,
           RectF(static_cast<float>(tx), static_cast<float>(line1 - 1), static_cast<float>(text_width),
                 static_cast<float>(h - line1)),
           165);

  ControlLayout layout;
  layout.info = Rect(0, 0, tx + text_width, h);
  const int by = (h - btn) / 2;
  const int bx = tx + text_width + gap;
  layout.previous = Rect(bx, by, btn, btn);
  layout.play = Rect(bx + btn + btn_gap, by, btn, btn);
  layout.next = Rect(bx + (btn + btn_gap) * 2, by, btn, btn);
  DrawButton(canvas, Button::kPrevious, layout.previous, playing, hovered == Button::kPrevious);
  DrawButton(canvas, Button::kPlay, layout.play, playing, hovered == Button::kPlay, mute_button, muted);
  DrawButton(canvas, Button::kNext, layout.next, playing, hovered == Button::kNext);
  return layout;
}

// Vector button icons (rounded triangle / bars / muted speaker), with a faint
// circle behind on hover.
void TaskbarLyricsPainter::DrawButton(const Canvas& canvas, Button kind, const Rect& rect, bool playing,
                                      bool hovered, bool mute_button, bool muted) {
  Graphics* g = canvas.graphics;
  const BYTE r = canvas.color.GetR(), gg = canvas.color.GetG(), b = canvas.color.GetB();
  // Buttons keep a usable minimum opacity, so they can still be clicked when
  // everything is very faint
  const int opacity = (std::max)(60, canvas.opacity);
  if (hovered) {
    SolidBrush halo(Color(static_cast<BYTE>(38 * opacity / 100), r, gg, b));
    g->FillEllipse(&halo, rect);
  }
  SolidBrush brush(Color(static_cast<BYTE>(240 * opacity / 100), r, gg, b));
  Gdiplus::Pen round(&brush, rect.Width * 0.06f);
  round.SetLineJoin(Gdiplus::LineJoinRound);

  const float s = rect.Width * 0.40f;  // icon side length
  const float cx = rect.X + rect.Width / 2.0f;
  const float cy = rect.Y + rect.Height / 2.0f;
  const float x0 = cx - s / 2, y0 = cy - s / 2;

  // Solid triangle (pointing right if [right], otherwise left), stroked with a
  // round pen to round off the corners
  auto triangle = [&](float left, float width, bool right) {
    PointF pts[3];
    if (right) {
      pts[0] = PointF(left, y0);
      pts[1] = PointF(left, y0 + s);
      pts[2] = PointF(left + width, cy);
    } else {
      pts[0] = PointF(left + width, y0);
      pts[1] = PointF(left + width, y0 + s);
      pts[2] = PointF(left, cy);
    }
    g->FillPolygon(&brush, pts, 3);
    g->DrawPolygon(&round, pts, 3);
  };
  auto bar = [&](float left, float width) {
    GraphicsPath path;
    RoundRect(&path, RectF(left, y0, width, s), width / 2);
    g->FillPath(&brush, &path);
  };

  switch (kind) {
    case Button::kPlay:
      if (mute_button) {
        // Speaker body (rectangle on the left + trapezoid cone)
        PointF speaker[6] = {
            PointF(x0 + s * 0.04f, cy - s * 0.16f),
            PointF(x0 + s * 0.24f, cy - s * 0.16f),
            PointF(x0 + s * 0.50f, y0 + s * 0.10f),
            PointF(x0 + s * 0.50f, y0 + s * 0.90f),
            PointF(x0 + s * 0.24f, cy + s * 0.16f),
            PointF(x0 + s * 0.04f, cy + s * 0.16f),
        };
        g->FillPolygon(&brush, speaker, 6);
        g->DrawPolygon(&round, speaker, 6);
        Gdiplus::Pen stroke(&brush, (std::max)(1.3f, rect.Width * 0.075f));
        stroke.SetStartCap(Gdiplus::LineCapRound);
        stroke.SetEndCap(Gdiplus::LineCapRound);
        if (muted) {
          // Mute cross
          g->DrawLine(&stroke, x0 + s * 0.66f, cy - s * 0.18f, x0 + s * 0.96f, cy + s * 0.18f);
          g->DrawLine(&stroke, x0 + s * 0.96f, cy - s * 0.18f, x0 + s * 0.66f, cy + s * 0.18f);
        } else {
          // Sound wave arcs (two)
          g->DrawArc(&stroke, x0 + s * 0.44f, cy - s * 0.22f, s * 0.34f, s * 0.44f, -55.0f, 110.0f);
          g->DrawArc(&stroke, x0 + s * 0.48f, cy - s * 0.36f, s * 0.50f, s * 0.72f, -55.0f, 110.0f);
        }
      } else if (playing) {
        bar(cx - s * 0.36f, s * 0.26f);
        bar(cx + s * 0.10f, s * 0.26f);
      } else {
        triangle(x0 + s * 0.12f, s * 0.86f, true);  // optical centering: the triangle's centroid sits left, so shift it right a bit
      }
      break;
    case Button::kNext:
      triangle(x0, s * 0.72f, true);
      bar(x0 + s * 0.80f, s * 0.18f);
      break;
    case Button::kPrevious:
      bar(x0 + s * 0.02f, s * 0.18f);
      triangle(x0 + s * 0.28f, s * 0.72f, false);
      break;
    case Button::kNone:
      break;
  }
}
