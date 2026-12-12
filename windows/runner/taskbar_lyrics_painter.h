#ifndef RUNNER_TASKBAR_LYRICS_PAINTER_H_
#define RUNNER_TASKBAR_LYRICS_PAINTER_H_

#include <map>
#include <memory>
#include <string>
#include <tuple>
#include <utility>
#include <vector>

#include "gdiplus_include.h"
#include "taskbar_lyrics_state.h"

// 任务栏歌词的 GDI+ 绘制（只在任务栏窗口线程使用）。
//
// 两种画面：
// - 歌词：三行「胶片」（上一句 / 当前句 / 下一句）整体上滚切换；当前句大而亮，下一句小而暗；
//   长句先缩小（最低 72%），仍放不下就均分折成两行铺满高度（此时不做上滚）；
//   当前句带译文（双语歌词）时改为原文在上（大）、译文在下（小字渐暗）两行铺满，同样不做上滚；
//   当前句带逐字时间轴（富歌词）时画逐字扫光：已唱部分全亮、未唱部分压暗，正在唱的词按进度用一段渐变
//   柔和过渡；每个词开唱后在 max(1 秒, 词时长) 内缓缓上浮一点（与 App 内播放页一致）；
//   三种排法都一样（折行时按两排分别裁），译文行始终整行显示；
// - 控制条：封面 + 歌名 / 歌手 + 上一首 / 播放暂停 / 下一首（没有同步歌词或鼠标悬停时）。
// 字体优先用 App 自带的 MiSans，韩文 / 泰文等 MiSans 没有的文字换系统字体。
class TaskbarLyricsPainter {
 public:
  struct Canvas {
    Gdiplus::Graphics* graphics;
    int width;
    int height;
    double scale;          // 任务栏 DPI / 96
    Gdiplus::Color color;  // 文字颜色（不含整体不透明度）
    int opacity;           // 15 ~ 100
    double font_scale;     // 歌词字号倍率（用户设置，0.8 ~ 1.3）
  };

  // 控制条各区域（客户区坐标），用于命中测试。
  struct ControlLayout {
    Gdiplus::Rect info;  // 封面 + 文字：点按打开 Flutify
    Gdiplus::Rect previous;
    Gdiplus::Rect play;
    Gdiplus::Rect next;
  };

  enum class Button { kNone, kPrevious, kPlay, kNext };

  // 逐字扫光进度：[words] 为当前句的逐字时间轴（为空 / nullptr 时整行照常点亮）；
  // [index] 为正在唱（或最近唱完）的词，-1 表示第一个词还没开始；[fraction] 为该词的进度（0 ~ 1）；
  // [lifts] 为每个词的上浮进度（0 = 原位，1 = 浮到顶，已做缓动；nullptr 表示不上浮），与 [words] 一一对应。
  struct Karaoke {
    const std::vector<taskbar_lyrics::Word>* words;
    int index;
    float fraction;
    const std::vector<float>* lifts = nullptr;
  };

  TaskbarLyricsPainter();
  ~TaskbarLyricsPainter();

  TaskbarLyricsPainter(const TaskbarLyricsPainter&) = delete;
  TaskbarLyricsPainter& operator=(const TaskbarLyricsPainter&) = delete;

  // 当前句是否需要折成两行。
  bool NeedsWrap(const Canvas& canvas, const std::wstring& current);

  // [current_translation]：当前句的译文（双语歌词）；非空时当前句改为「原文 + 译文小字」两行布局。
  // [progress]：切句动画进度（0 = 刚切换，1 = 静止），已做缓动。
  // [karaoke]：当前句的逐字扫光进度（words 为空时与逐行歌词完全一致）。
  void PaintLyrics(const Canvas& canvas, const std::wstring& previous, const std::wstring& current,
                   const std::wstring& next, const std::wstring& current_translation, float progress,
                   const Karaoke& karaoke);

  ControlLayout PaintControl(const Canvas& canvas, const std::wstring& title, const std::wstring& artist,
                             Gdiplus::Bitmap* art, bool playing, Button hovered, bool mute_button = false,
                             bool muted = false);

 private:
  // 缓存淘汰只在绘制入口（尚未持有任何 Font*）进行，FontFor 本身不淘汰
  void TrimCaches();
  bool WrapNeeded(const Canvas& canvas, const std::wstring& current);
  Gdiplus::Font* FontFor(const std::wstring& text, double points, bool bold);
  const Gdiplus::FontFamily* FamilyFor(const std::wstring& text, bool bold);
  const Gdiplus::FontFamily* SystemFamily(const wchar_t* name);
  float MeasureWidth(Gdiplus::Graphics* g, const std::wstring& text, Gdiplus::Font* font);
  void DrawText(const Canvas& canvas, const std::wstring& text, Gdiplus::Font* font, const Gdiplus::RectF& rect,
                int alpha);
  void DrawFilmLine(const Canvas& canvas, const std::wstring& text, float top, float slot, double big_pt,
                    double small_pt, double width_scale, const Karaoke* karaoke = nullptr);

  // 逐字扫光的一排文字：[text] 是整行原文里从 [offset] 开始的一段（折行时一行拆成两排）。
  // 词的横向位置用 [measure_font] 排版测得并缓存；[draw_font] 与之不同（切句动画中字号在变）时按字号比例缩放，
  // 不逐帧重新排版。
  struct KaraokeRow {
    std::wstring text;
    int offset;
    Gdiplus::Font* measure_font;
    Gdiplus::Font* draw_font;
    Gdiplus::RectF rect;
    float x_scale;
  };
  void DrawKaraoke(const Canvas& canvas, const std::vector<KaraokeRow>& rows, const Karaoke& karaoke,
                   int sung_alpha, int unsung_alpha);
  // 正在唱的词：用横向渐变画出柔和的扫光边缘（[edge] 为渐变中心的横坐标，[feather] 为过渡宽度）。
  // [left, right] 为这一段的横向范围（绝对坐标），绘制前已按它裁剪。
  void DrawSweepText(const Canvas& canvas, const std::wstring& text, Gdiplus::Font* font, const Gdiplus::RectF& rect,
                     float left, float right, float edge, float feather, bool rtl, int sung_alpha,
                     int unsung_alpha);
  // 一排文字里若干 UTF-16 区间 [first, second) 的横向范围（相对排版矩形左边，left / right）；
  // 被省略号裁掉的区间宽度为 0。按字体 + 宽度 + 区间 + 文字缓存。
  const std::vector<std::pair<float, float>>& MeasureRanges(Gdiplus::Graphics* g, const std::wstring& text,
                                                             Gdiplus::Font* font, const Gdiplus::RectF& layout,
                                                             const std::vector<std::pair<int, int>>& ranges);
  void DrawButton(const Canvas& canvas, Button kind, const Gdiplus::Rect& rect, bool playing, bool hovered,
                  bool mute_button = false, bool muted = false);

  // App 自带的 MiSans（Demibold 作粗体、Regular 作常规）；加载失败时为空，退回系统字体
  std::unique_ptr<Gdiplus::PrivateFontCollection> bold_collection_;
  std::unique_ptr<Gdiplus::PrivateFontCollection> regular_collection_;
  std::unique_ptr<Gdiplus::FontFamily> bold_family_;
  std::unique_ptr<Gdiplus::FontFamily> regular_family_;
  std::map<std::wstring, std::unique_ptr<Gdiplus::FontFamily>> system_families_;

  // 字体对象与测宽结果缓存：动画期间每帧都要画同几句歌词
  std::map<std::tuple<const Gdiplus::FontFamily*, int, bool>, std::unique_ptr<Gdiplus::Font>> fonts_;
  std::map<std::wstring, float> widths_;
  // 逐字扫光的词位置缓存（同样以 Font* 地址为键，与字体缓存同进同退）：换句时排版一次，之后每帧只改裁剪
  std::map<std::wstring, std::vector<std::pair<float, float>>> ranges_;

  std::unique_ptr<Gdiplus::StringFormat> text_format_;
};

#endif  // RUNNER_TASKBAR_LYRICS_PAINTER_H_
