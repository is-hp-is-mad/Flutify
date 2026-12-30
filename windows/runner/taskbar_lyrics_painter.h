#ifndef RUNNER_TASKBAR_LYRICS_PAINTER_H_
#define RUNNER_TASKBAR_LYRICS_PAINTER_H_

#include <cstdint>
#include <map>
#include <memory>
#include <string>
#include <tuple>
#include <utility>
#include <vector>

#include "gdiplus_include.h"
#include "taskbar_lyrics_pace.h"
#include "taskbar_lyrics_state.h"

// GDI+ drawing for taskbar lyrics (used only on the taskbar window thread).
//
// Three views:
// - Lyrics: a three-line "film strip" (previous / current / next line) that
//   scrolls up as a whole on a line change; the current line is large and
//   bright, the next line small and dim;
//   long lines shrink first (to 72% at most), and if they still don't fit
//   they are split evenly into two lines filling the height (no scroll-up
//   then);
//   when the current line has a translation (bilingual lyrics), it becomes
//   two lines filling the height, original on top (large) and translation
//   below (small, dimmed), also without scroll-up;
//   when the current line has word timing (rich lyrics), a word-by-word sweep
//   is drawn: the sung part fully lit, the unsung part dimmed, and the word
//   being sung eased across with a gradient by its progress; once a word
//   starts it slowly lifts a little over max(1 second, word duration) (same as
//   the in-app player screen);
//   all three layouts work the same way (when wrapped, each row is clipped
//   separately), and the translation line always shows as a whole;
//   optionally particles gather in the strokes where the line is being sung
//   and are gone where the text behind the sweep is fully lit;
// - Control bar: cover + title / artist + previous / play-pause / next (when
//   there are no synced lyrics or the mouse hovers);
// - Icon: only the cover, when the app buttons leave no room for more.
// Fonts prefer the app's bundled MiSans; text MiSans lacks, such as Korean /
// Thai, uses a system font.
class TaskbarLyricsPainter {
 public:
  struct Canvas {
    Gdiplus::Graphics* graphics;
    int width;
    int height;
    double scale;          // taskbar DPI / 96
    Gdiplus::Color color;  // text color (without the overall opacity)
    int opacity;           // 15 ~ 100
    double font_scale;     // lyrics font scale (user setting, 0.8 ~ 1.3)
  };

  // Areas of the control bar (client coordinates), for hit testing.
  struct ControlLayout {
    Gdiplus::Rect info;  // cover + text: tap to open Flutify
    Gdiplus::Rect previous;
    Gdiplus::Rect play;
    Gdiplus::Rect next;
  };

  enum class Button { kNone, kPrevious, kPlay, kNext };

  // Word-by-word sweep progress: [words] is the current line's word timing
  // (when empty / nullptr the whole line lights up as usual);
  // [index] is the word being sung (or most recently finished), -1 means the
  // first word has not started; [fraction] is that word's progress (0 ~ 1);
  // [lifts] is each word's lift progress (0 = in place, 1 = at the top, already
  // eased; nullptr means no lift), one per entry of [words].
  struct Karaoke {
    const std::vector<taskbar_lyrics::Word>* words;
    int index;
    float fraction;
    const std::vector<float>* lifts = nullptr;
    int64_t now_ms = 0;
    // Particles at the sweep: 0 = none, up to 100
    int particle_density = 0;
    taskbar_lyrics::ParticleKind particle_kind = taskbar_lyrics::ParticleKind::kSpecks;
    // Needed for particles
    const ParticlePace* pace = nullptr;
  };

  TaskbarLyricsPainter();
  ~TaskbarLyricsPainter();

  TaskbarLyricsPainter(const TaskbarLyricsPainter&) = delete;
  TaskbarLyricsPainter& operator=(const TaskbarLyricsPainter&) = delete;

  // Whether the current line needs to wrap onto two lines.
  bool NeedsWrap(const Canvas& canvas, const std::wstring& current);

  // [current_translation]: the current line's translation (bilingual lyrics);
  // when non-empty the current line switches to a two-line "original + small
  // translation" layout.
  // [progress]: line-change animation progress (0 = just changed, 1 = at rest),
  // already eased.
  // [karaoke]: word-by-word sweep progress for the current line (with empty
  // words it behaves exactly like line-synced lyrics).
  // Returns where the text ends (client coordinates): lyrics start at the left,
  // so the rest of the window is empty.
  int PaintLyrics(const Canvas& canvas, const std::wstring& previous, const std::wstring& current,
                  const std::wstring& next, const std::wstring& current_translation, float progress,
                  const Karaoke& karaoke);

  ControlLayout PaintControl(const Canvas& canvas, const std::wstring& title, const std::wstring& artist,
                             Gdiplus::Bitmap* art, bool playing, Button hovered, bool mute_button = false,
                             bool muted = false);

  // Only a small icon, for a taskbar without room for more: the cover, or a note
  // when there is none.
  void PaintIcon(const Canvas& canvas, Gdiplus::Bitmap* art, bool hovered);

 private:
  void DrawCover(const Canvas& canvas, Gdiplus::Bitmap* art, int left, int top, int size);
  // Cache eviction happens only at the paint entry point (while no Font* is
  // held); FontFor itself never evicts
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

  // One row of text for the word-by-word sweep: [text] is the part of the full
  // original line starting at [offset] (a wrapped line splits into two rows).
  // Word x positions are laid out and cached with [measure_font]; when
  // [draw_font] differs (the font size changes during the line-change
  // animation), they are scaled by the size ratio instead of re-laid out every
  // frame.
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
  // Points spread over the ink of a row, relative to its layout rect; from
  // coarse to fine, so a lower density takes fewer from the start.
  struct Points {
    std::vector<Gdiplus::PointF> all;
    // How many from the start are far enough apart for large shapes
    size_t coarse = 0;
  };
  const Points& PointsFor(const KaraokeRow& row, double scale);
  // The particles of one word in one row. [left, right] is where it is in the
  // row; [passed] is how far the sweep has come in it, [before, total] which
  // part of the whole word it is.
  void DrawParticles(const Canvas& canvas, const KaraokeRow& row, const Karaoke& karaoke,
                     const taskbar_lyrics::Word& word, float left, float right, float before, float total,
                     float passed, float feather, float lift, bool rtl);

  // The word being sung: a horizontal gradient draws a soft sweep edge ([edge]
  // is the gradient center's x, [feather] the transition width).
  // [left, right] is this segment's horizontal extent (absolute coordinates);
  // drawing is already clipped to it.
  void DrawSweepText(const Canvas& canvas, const std::wstring& text, Gdiplus::Font* font, const Gdiplus::RectF& rect,
                     float left, float right, float edge, float feather, bool rtl, int sung_alpha,
                     int unsung_alpha);
  // Horizontal extents (left / right, relative to the layout rect's left edge)
  // of several UTF-16 ranges [first, second) in one row of text;
  // ranges clipped by the ellipsis have width 0. Cached by font + width + ranges
  // + text.
  const std::vector<std::pair<float, float>>& MeasureRanges(Gdiplus::Graphics* g, const std::wstring& text,
                                                             Gdiplus::Font* font, const Gdiplus::RectF& layout,
                                                             const std::vector<std::pair<int, int>>& ranges);
  void DrawButton(const Canvas& canvas, Button kind, const Gdiplus::Rect& rect, bool playing, bool hovered,
                  bool mute_button = false, bool muted = false);

  // The app's bundled MiSans (Demibold as bold, Regular as regular); null if
  // loading failed, falling back to system fonts
  std::unique_ptr<Gdiplus::PrivateFontCollection> bold_collection_;
  std::unique_ptr<Gdiplus::PrivateFontCollection> regular_collection_;
  std::unique_ptr<Gdiplus::FontFamily> bold_family_;
  std::unique_ptr<Gdiplus::FontFamily> regular_family_;
  std::map<std::wstring, std::unique_ptr<Gdiplus::FontFamily>> system_families_;

  // Cache of font objects and measured widths: the same few lyric lines are
  // drawn every frame during animation
  std::map<std::tuple<const Gdiplus::FontFamily*, int, bool>, std::unique_ptr<Gdiplus::Font>> fonts_;
  std::map<std::wstring, float> widths_;
  // Cache of word positions for the word-by-word sweep (also keyed by Font*
  // address, living and dying with the font cache): laid out once per line
  // change, after which each frame only changes the clipping
  std::map<std::wstring, std::vector<std::pair<float, float>>> ranges_;
  // Cache of particle places, keyed the same way: worked out once per line
  std::map<std::wstring, Points> points_;

  std::unique_ptr<Gdiplus::StringFormat> text_format_;
};

#endif  // RUNNER_TASKBAR_LYRICS_PAINTER_H_
