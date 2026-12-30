#ifndef RUNNER_TASKBAR_LYRICS_STATE_H_
#define RUNNER_TASKBAR_LYRICS_STATE_H_

#include <windows.h>

#include <cstdint>
#include <mutex>
#include <string>
#include <vector>

// Taskbar lyrics: state shared between the Flutter platform thread (writer)
// and the taskbar window thread (reader).
//
// When the platform thread receives a push from Dart, it updates the state
// under the lock, bumps the matching version number, then notifies the window
// thread; every frame the window thread compares version numbers under the
// lock and copies the large data (lyric lines, cover bytes) only when it
// changed.
namespace taskbar_lyrics {

// One word in the word timing: times + its UTF-16 index range [begin, end) in
// the full original line.
struct Word {
  int64_t start_ms = 0;
  int64_t end_ms = 0;
  int begin = 0;
  int end = 0;
};

struct LyricLine {
  int64_t start_ms = 0;
  std::wstring text;
  // Translation (bilingual lyrics); when empty the current line draws only the
  // original text
  std::wstring translation;
  // Word timing (rich lyrics); when empty the whole line lights up at once
  // (line-synced lyrics). Indices are validated only when parsed on the platform
  // thread
  std::vector<Word> words;
};

// Text color: automatic (black / white based on how light the taskbar
// background is), white, black, follow the accent color, custom.
enum class ColorMode { kAuto, kWhite, kBlack, kAccent, kCustom };

// What the particles of the word-by-word sweep look like; same order as
// LyricsParticleKind on the Dart side.
enum class ParticleKind { kSpecks, kSnow, kStars, kPetals, kBubbles, kEmbers };

struct Style {
  ColorMode mode = ColorMode::kAuto;
  uint32_t custom = 0xFF1ED760;
  // The accent color has two levels: the light one on a dark taskbar and the
  // dark one on a light taskbar, to keep contrast
  uint32_t accent_on_dark = 0xFF1ED760;
  uint32_t accent_on_light = 0xFF1DB954;
  int font_scale = 100;  // lyrics font size percentage (80 ~ 130)
  int offset = 0;  // moved along the taskbar, percent of its width (-100 = left ~ 100 = right)
  int opacity = 100;  // overall text opacity (15 ~ 100)
  // Particles where a line is being sung: how dense (0 = none, up to 100)
  int particle_density = 0;
  ParticleKind particle_kind = ParticleKind::kSpecks;
};

// Context menu and placeholder text (in the app's UI language).
struct Labels {
  std::wstring open = L"Open Flutify";
  std::wstring refetch = L"Reload lyrics";
  std::wstring disable = L"Turn off taskbar lyrics";
};

struct Shared {
  std::mutex mutex;

  // Track (title / artist); the window is hidden when has_track is false
  uint64_t track_version = 0;
  bool has_track = false;
  std::wstring title;
  std::wstring artist;

  // Raw cover bytes (JPEG / PNG), decoded by the window thread itself
  uint64_t art_version = 0;
  std::vector<uint8_t> art;

  // Line-synced lyrics; when empty the control bar is shown (cover + title +
  // skip buttons)
  uint64_t lyrics_version = 0;
  std::vector<LyricLine> lines;

  // Playback position anchor: position = anchor_ms + (now - anchor_tick) (while
  // playing)
  bool playing = false;
  bool mute_button = false;  // when true the middle control-bar button becomes mute/unmute (discovery feed preview)
  bool muted = false;
  int64_t anchor_ms = 0;
  ULONGLONG anchor_tick = 0;

  uint64_t style_version = 0;
  Style style;
  Labels labels;

  // How the lyrics are placed on the taskbar, for the app's log (written by the
  // window thread)
  std::wstring layout_note;
};

// Events (wparam) the window thread posts to the Flutter main window,
// forwarded to Dart by TaskbarLyrics::HandleMessage.
enum class Event : WPARAM { kPrevious = 1, kToggle, kNext, kOpen, kRefetch, kDisable, kLayout };

// Private message from the window thread → the Flutter main window (WM_APP
// range, avoiding media_controls' 0x51 / 0x52).
constexpr UINT kEventMessage = WM_APP + 0x61;

}  // namespace taskbar_lyrics

#endif  // RUNNER_TASKBAR_LYRICS_STATE_H_
