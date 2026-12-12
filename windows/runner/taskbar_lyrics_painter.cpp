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

// 点 → 像素（画布按 96 DPI 计，缩放已含在 scale 里）。
constexpr double kPointToPixel = 96.0 / 72.0;

// 长句最多缩到 72%，再放不下就折行。
constexpr float kMinScale = 0.72f;

// 歌词字号（点，乘以任务栏缩放）：当前句 / 下一句。
constexpr double kBigPt = 10.5;
constexpr double kSmallPt = 7.7;

// 逐字扫光：当前句未唱部分的不透明度（0 ~ 255，已唱部分为整行原本的亮度）。
// 与下一句的亮度（DrawFilmLine 里的 140）一致，切句上滚时从下一句槽位滑上来不会跳变。
constexpr int kUnsungAlpha = 140;

// 逐字上浮的高度与扫光边缘的羽化宽度（逻辑像素，乘以任务栏缩放与歌词字号倍率）。
// 任务栏字小，上浮比 App 内播放页（2dp）略小但更明显的比例；羽化约一个字宽。
constexpr double kLiftDip = 1.5;
constexpr double kFeatherDip = 12.0;

// GDI+ 一次 MeasureCharacterRanges 最多测 32 个区间。
constexpr int kMaxMeasureRanges = 32;

std::wstring FontPath(const wchar_t* file) {
  wchar_t exe[MAX_PATH];
  const DWORD length = GetModuleFileNameW(nullptr, exe, MAX_PATH);
  std::wstring dir(exe, length);
  dir = dir.substr(0, dir.find_last_of(L"\\/") + 1);
  return dir + L"data\\flutter_assets\\assets\\fonts\\MiSans\\" + file;
}

// 从字体文件加载唯一的字体族；失败返回空。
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

// 从右往左书写的文字（希伯来 / 阿拉伯）：逐字扫光从右往左推进。
bool IsRtl(const std::wstring& text) {
  return Contains(text, 0x0590, 0x08FF) || Contains(text, 0xFB1D, 0xFDFF) || Contains(text, 0xFE70, 0xFEFF);
}

// 长句折两行：优先在正中附近的空格处断开，没有空格（中日文）就从正中断。
// [a_offset] / [b_offset]：两半在 [source] 里的起点（逐字扫光据此把词分到两排）。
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

// 字体对象须先于字体族、字体族须先于字体集合释放
TaskbarLyricsPainter::~TaskbarLyricsPainter() {
  // 测宽缓存以 Font* 地址为键，与字体缓存同进同退
  widths_.clear();
  ranges_.clear();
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
  // GDI+ 对私有字体不做缺字回退：MiSans 没有的文字直接换成覆盖它的系统字体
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
  // 字号按 0.25pt 取整作为缓存键，动画期间字号连续变化也不会无限增长
  const int quarter = static_cast<int>(std::lround(points * 4));
  const auto key = std::make_tuple(family, quarter, bold);
  auto it = fonts_.find(key);
  if (it != fonts_.end()) return it->second.get();
  // 私有 MiSans 的 Demibold 本身就是粗体字重；系统字体用 Bold 样式
  const bool own = family == bold_family_.get() || family == regular_family_.get();
  const int style = bold && !own ? Gdiplus::FontStyleBold : Gdiplus::FontStyleRegular;
  auto font = std::make_unique<Font>(family, static_cast<Gdiplus::REAL>(quarter / 4.0 * kPointToPixel), style,
                                     Gdiplus::UnitPixel);
  Font* result = font.get();
  // 这里不做淘汰：调用方可能还持有本轮先取到的 Font*（如双语分支的 ofont），清空会悬空。
  // 淘汰统一放在每轮绘制入口的 TrimCaches()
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

// 每轮绘制开始、尚未取得任何 Font* 时调用：字体与测宽缓存一起淘汰。
// 测宽缓存以 Font* 地址为键，字体释放后地址可能被新字体复用，必须同时清空，否则会命中过期宽度。
void TaskbarLyricsPainter::TrimCaches() {
  if (fonts_.size() > 96 || widths_.size() > 512 || ranges_.size() > 64) {
    widths_.clear();
    ranges_.clear();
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

void TaskbarLyricsPainter::PaintLyrics(const Canvas& canvas, const std::wstring& previous,
                                       const std::wstring& current, const std::wstring& next,
                                       const std::wstring& current_translation, float progress,
                                       const Karaoke& karaoke) {
  TrimCaches();
  const bool sweep = karaoke.words && !karaoke.words->empty();
  const double big_pt = kBigPt * canvas.scale * canvas.font_scale;
  const double small_pt = kSmallPt * canvas.scale * canvas.font_scale;
  const float pad = static_cast<float>(8 * canvas.scale);
  const float avail = canvas.width - pad * 2;

  if (!current_translation.empty()) {
    // 双语：原文在上（大 / 亮）、译文在下（小 / 暗）铺满整高，无上滚；
    // 两行同时逐级缩小，仍放不下由省略号裁切（DrawText 的 TrimmingEllipsis）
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
    return;
  }

  if (WrapNeeded(canvas, current)) {
    // 折两行：均分成两半铺满整高，无上滚；字号逐级缩小到两半都放得下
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
    if (sweep) {
      DrawKaraoke(canvas,
                  {{a, static_cast<int>(a_offset), font, font, RectF(pad, 0, avail, half), 1.0f},
                   {b, static_cast<int>(b_offset), font, font, RectF(pad, half, avail, canvas.height - half), 1.0f}},
                  karaoke, 255, kUnsungAlpha);
      return;
    }
    DrawText(canvas, a, font, RectF(pad, 0, avail, half), 255);
    DrawText(canvas, b, font, RectF(pad, half, avail, canvas.height - half), 255);
    return;
  }

  // 当前句尽量缩放到放得下，而不是省略
  const float width = MeasureWidth(canvas.graphics, current, FontFor(current, big_pt, true));
  const double scale = width > avail && width > 1 ? (std::max)(static_cast<double>(kMinScale), static_cast<double>(avail / width)) : 1.0;
  // 三行胶片：上一句 / 当前句 / 下一句，整体向上平移一个槽位
  const float slot = canvas.height * 0.60f;
  const float offset = slot * progress;
  DrawFilmLine(canvas, previous, 0 - offset, slot, big_pt, small_pt, 1.0);
  DrawFilmLine(canvas, current, slot - offset, slot, big_pt, small_pt, scale, sweep ? &karaoke : nullptr);
  DrawFilmLine(canvas, next, 2 * slot - offset, slot, big_pt, small_pt, 1.0);
}

// 按纵向位置决定字号与透明度：靠上 = 当前句（大 / 亮），靠下 = 下一句（小 / 暗）。
void TaskbarLyricsPainter::DrawFilmLine(const Canvas& canvas, const std::wstring& text, float top, float slot,
                                        double big_pt, double small_pt, double width_scale,
                                        const Karaoke* karaoke) {
  if (text.empty()) return;
  const float t = top / slot;  // 0 = 当前槽，1 = 下一句槽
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
    // 词位置按静止在当前槽位时的字号排版（换句时测一次）；切句上滚途中字号在变，按字号比例缩放位置，
    // 不逐帧重排。未唱部分不亮于下一句的亮度，从下一句槽位滑上来时亮度连续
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
  // 与 DrawText 同一套排版参数（不折行、省略号裁切），测得的位置与实际绘制一致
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

// 逐字扫光 + 上浮：把每排横向切成若干段，每段只画一次，裁剪区互不重叠，交界处不会叠画加粗：
// - 已唱的词（及相邻已唱词之间的空白 / 标点）：[sung_alpha]，按各自的上浮高度画；
// - 正在唱的词：横向渐变，从已唱亮度柔和过渡到未唱亮度（扫光边缘带羽化，与 App 内一致）；
// - 还没唱、但已开始上浮的词（上浮比扫光略早一点）：[unsung_alpha]，按上浮高度画；
// - 其余部分：[unsung_alpha]，原位。
// 上浮高度相同的段合并成一个裁剪区一次画完（已唱完的词都停在顶上），每帧通常只有几次 DrawString。
// 每排总是测整句所有词的位置（与进度无关，缓存键不随进度变化），每帧只重算裁剪区。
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

  // 每个词落在各排里的片段（折行时一个中日文词可能被拆到两排），按词序、排序排列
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
      if (bounds[k].second <= bounds[k].first) continue;  // 被省略号裁掉
      pieces.push_back({r, owners[k], bounds[k].first * row.x_scale, bounds[k].second * row.x_scale});
    }
  }
  std::stable_sort(pieces.begin(), pieces.end(), [](const Piece& a, const Piece& b) { return a.word < b.word; });

  // 正在唱的词：渐变中心从词头前半个羽化宽度扫到词尾后半个羽化宽度，进度 0 时整词未唱、1 时整词已唱
  float partial_width = 0;
  for (const Piece& piece : pieces) {
    if (piece.word == current_word) partial_width += piece.right - piece.left;
  }
  const float sweep_edge = (partial_width + feather) * fraction - feather / 2;

  // 同一排、同一亮度、同一上浮高度（量化到 1/64）的段合并成一个裁剪区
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

  float consumed = 0;  // 正在唱的词已经走过的片段宽度（按词序）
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
      const float local = sweep_edge - consumed;  // 渐变中心相对这一片段词头的位置
      consumed += width;
      const float edge = rtl ? piece.right - local : piece.left + local;
      sweeps.push_back({piece.row, piece.left, piece.right, edge, lift});
      handled[piece.row]->Union(RectF(rows[piece.row].rect.X + piece.left, 0, width, canvas_h));
      lit = local > 0;
    } else if (lift > 0) {
      add_span(piece.row, false, lift, piece.left, piece.right);
    }
    if (!lit) continue;
    // 同一排相邻两个已唱的词之间的空白 / 标点也点亮（与 App 内扫光一致：扫到下一个词开头时跨过间隙），
    // 跟着前一个词的高度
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
    // 其余部分（还没唱也没浮起的词、词与词之间没点亮的空白）：原位、未唱亮度
    g->SetClip(full, Gdiplus::CombineModeReplace);
    g->ExcludeClip(handled[r].get());
    DrawText(canvas, row.text, row.draw_font, row.rect, unsung_alpha);
    g->ResetClip();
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
    // 渐变整段落在这一片段之外：整段同一亮度，不必建渐变画刷
    // 横排：渐变中心左边是已唱；从右往左书写时右边是已唱
    const bool all_sung = rtl ? edge + half <= left : edge - half >= right;
    DrawText(canvas, text, font, rect, all_sung ? sung_alpha : unsung_alpha);
    return;
  }
  // GDI+ 的线性渐变在画刷范围外会平铺重复，所以画刷铺满整个片段（两边各多出一个羽化宽度），
  // 用插值颜色在 [edge - half, edge + half] 之间过渡，其余位置是纯色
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
  // 从左到右：横排文字的已唱部分在左；从右往左书写的文字已唱部分在右
  const Color& start = rtl ? dim : lit;
  const Color& end = rtl ? lit : dim;
  Gdiplus::LinearGradientBrush brush(PointF(x0, 0), PointF(x1, 0), start, end);
  const Color colors[4] = {start, start, end, end};
  const Gdiplus::REAL positions[4] = {0.0f, a, b, 1.0f};
  brush.SetInterpolationColors(colors, positions, 4);
  canvas.graphics->DrawString(text.c_str(), static_cast<INT>(text.size()), font, rect, text_format_.get(), &brush);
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

  // 左对齐紧凑排布：文字取自然宽度（不超过 230），按钮紧跟其后，右侧留空透明
  const float natural =
      (std::max)(MeasureWidth(g, title, title_font), MeasureWidth(g, artist, artist_font));
  int text_width = static_cast<int>((std::min)(natural + 2.0, 230 * sc));
  const int content_max = canvas.width - (pad + art_size + gap) - (gap + buttons_width + pad);
  if (text_width > content_max) text_width = (std::max)(static_cast<int>(40 * sc), content_max);

  // 封面（圆角，跟随整体不透明度）
  const int ax = pad;
  const int ay = (h - art_size) / 2;
  {
    GraphicsPath clip;
    RoundRect(&clip, RectF(static_cast<float>(ax), static_cast<float>(ay), static_cast<float>(art_size),
                           static_cast<float>(art_size)),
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
      g->DrawImage(art, Rect(ax, ay, art_size, art_size), 0, 0, static_cast<INT>(art->GetWidth()),
                   static_cast<INT>(art->GetHeight()), Gdiplus::UnitPixel, &attributes);
    } else {
      SolidBrush fill(Color(static_cast<BYTE>(60 * canvas.opacity / 100), canvas.color.GetR(), canvas.color.GetG(),
                            canvas.color.GetB()));
      g->FillRectangle(&fill, ax, ay, art_size, art_size);
      DrawText(canvas, L"\u266A", FontFor(L"\u266A", 12 * sc, true),
               RectF(ax + art_size * 0.3f, static_cast<float>(ay), static_cast<float>(art_size),
                     static_cast<float>(art_size)),
               200);
    }
    g->ResetClip();
  }

  // 两行文字：歌名（亮）/ 歌手（暗）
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

// 矢量按钮图标（圆角三角 / 竖条 / 喇叭静音），悬停时垫一个淡色圆。
void TaskbarLyricsPainter::DrawButton(const Canvas& canvas, Button kind, const Rect& rect, bool playing,
                                      bool hovered, bool mute_button, bool muted) {
  Graphics* g = canvas.graphics;
  const BYTE r = canvas.color.GetR(), gg = canvas.color.GetG(), b = canvas.color.GetB();
  // 按钮保留可用下限，整体很淡时也点得到
  const int opacity = (std::max)(60, canvas.opacity);
  if (hovered) {
    SolidBrush halo(Color(static_cast<BYTE>(38 * opacity / 100), r, gg, b));
    g->FillEllipse(&halo, rect);
  }
  SolidBrush brush(Color(static_cast<BYTE>(240 * opacity / 100), r, gg, b));
  Gdiplus::Pen round(&brush, rect.Width * 0.06f);
  round.SetLineJoin(Gdiplus::LineJoinRound);

  const float s = rect.Width * 0.40f;  // 图标边长
  const float cx = rect.X + rect.Width / 2.0f;
  const float cy = rect.Y + rect.Height / 2.0f;
  const float x0 = cx - s / 2, y0 = cy - s / 2;

  // 实心三角（[right] 朝右，否则朝左），描一圈圆角笔让尖角变圆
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
        // 喇叭主体（左侧矩形 + 梯形锥体）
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
          // 静音叉号
          g->DrawLine(&stroke, x0 + s * 0.66f, cy - s * 0.18f, x0 + s * 0.96f, cy + s * 0.18f);
          g->DrawLine(&stroke, x0 + s * 0.96f, cy - s * 0.18f, x0 + s * 0.66f, cy + s * 0.18f);
        } else {
          // 声波弧线（两道）
          g->DrawArc(&stroke, x0 + s * 0.44f, cy - s * 0.22f, s * 0.34f, s * 0.44f, -55.0f, 110.0f);
          g->DrawArc(&stroke, x0 + s * 0.48f, cy - s * 0.36f, s * 0.50f, s * 0.72f, -55.0f, 110.0f);
        }
      } else if (playing) {
        bar(cx - s * 0.36f, s * 0.26f);
        bar(cx + s * 0.10f, s * 0.26f);
      } else {
        triangle(x0 + s * 0.12f, s * 0.86f, true);  // 光学居中：三角重心偏左，整体右移一点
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
