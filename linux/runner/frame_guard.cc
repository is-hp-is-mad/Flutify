#include "frame_guard.h"

#include <dlfcn.h>

#include <algorithm>
#include <atomic>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <map>
#include <mutex>
#include <thread>
#include <vector>

namespace {

// The engine calls OpenGL through libepoxy, which exports each function as a
// global function pointer. The types are spelled out here so that the build
// needs no OpenGL headers.
using ReadPixels = void (*)(int x, int y, int width, int height,
                            unsigned format, unsigned type, void* pixels);
using TexImage2D = void (*)(unsigned target, int level, int internal_format,
                            int width, int height, int border, unsigned format,
                            unsigned type, const void* pixels);

constexpr unsigned kRgba = 0x1908;          // GL_RGBA
constexpr unsigned kUnsignedByte = 0x1401;  // GL_UNSIGNED_BYTE
constexpr size_t kBytesPerPixel = 4;

// One libepoxy function pointer that is replaced by [wrapper].
template <typename Function>
class Hook {
 public:
  bool find(const char* name) {
    slot_ = static_cast<Function*>(dlsym(RTLD_DEFAULT, name));
    return slot_ != nullptr;
  }

  void install(Function function) {
    wrapper_ = function;
    original_ = __atomic_exchange_n(slot_, wrapper_, __ATOMIC_SEQ_CST);
  }

  // libepoxy looks up the driver's function on the first call and stores it in
  // the pointer. It does so only while the pointer is its own, so that call
  // needs the pointer back for a moment.
  template <typename... Arguments>
  void call(Arguments... arguments) {
    std::unique_lock<std::mutex> lock(mutex_);
    if (resolved_) {
      lock.unlock();
      original_.load()(arguments...);
      return;
    }
    __atomic_store_n(slot_, original_.load(), __ATOMIC_SEQ_CST);
    original_.load()(arguments...);
    take();
    resolved_ = true;
  }

  // Another first call that slipped past the wrapper meanwhile can leave the
  // driver's function in the pointer.
  void restore() {
    const std::lock_guard<std::mutex> lock(mutex_);
    if (resolved_) take();
  }

 private:
  void take() {
    const Function current =
        __atomic_exchange_n(slot_, wrapper_, __ATOMIC_SEQ_CST);
    if (current != wrapper_) original_ = current;
  }

  Function* slot_ = nullptr;
  Function wrapper_ = nullptr;
  std::atomic<Function> original_{nullptr};
  std::mutex mutex_;
  bool resolved_ = false;
};

Hook<ReadPixels> read_pixels_hook;
Hook<TexImage2D> tex_image_2d_hook;

struct Frame {
  const void* pixels;
  int width;
  int height;
};

std::thread::id gtk_thread;
std::mutex frames_mutex;
// The last frame each engine copied out, by its raster thread. The engine holds
// its own lock while it copies and while it uploads, so the entry of a buffer
// that is being uploaded is always current.
std::map<std::thread::id, Frame> frames;

void on_read_pixels(int x, int y, int width, int height, unsigned format,
                    unsigned type, void* pixels) {
  read_pixels_hook.call(x, y, width, height, format, type, pixels);
  if (pixels == nullptr || format != kRgba || type != kUnsignedByte) return;
  tex_image_2d_hook.restore();
  const std::lock_guard<std::mutex> lock(frames_mutex);
  frames[std::this_thread::get_id()] = {pixels, width, height};
}

bool find_frame(const void* pixels, Frame* found) {
  const std::lock_guard<std::mutex> lock(frames_mutex);
  for (const auto& entry : frames) {
    if (entry.second.pixels != pixels) continue;
    *found = entry.second;
    return true;
  }
  return false;
}

// Puts [frame] in the top left corner of a [width] x [height] picture. The rest
// stays transparent and shows the background of the view. OpenGL stores the
// bottom row first.
std::vector<uint8_t> fit(const Frame& frame, int width, int height) {
  const size_t stride = width * kBytesPerPixel;
  const size_t frame_stride = frame.width * kBytesPerPixel;
  std::vector<uint8_t> fitted(stride * height);
  const auto* source = static_cast<const uint8_t*>(frame.pixels);
  const int rows = std::min(height, frame.height);
  for (int row = 1; row <= rows; row++) {
    std::memcpy(fitted.data() + (height - row) * stride,
                source + (frame.height - row) * frame_stride,
                std::min(stride, frame_stride));
  }
  return fitted;
}

void on_tex_image_2d(unsigned target, int level, int internal_format, int width,
                     int height, int border, unsigned format, unsigned type,
                     const void* pixels) {
  Frame frame;
  // Raster threads upload video pictures here too; only the GTK thread uploads
  // finished frames.
  if (pixels != nullptr && width > 0 && height > 0 && format == kRgba &&
      type == kUnsignedByte && std::this_thread::get_id() == gtk_thread &&
      find_frame(pixels, &frame) &&
      (frame.width != width || frame.height != height)) {
    const std::vector<uint8_t> fitted = fit(frame, width, height);
    tex_image_2d_hook.call(target, level, internal_format, width, height,
                           border, format, type,
                           static_cast<const void*>(fitted.data()));
    return;
  }
  tex_image_2d_hook.call(target, level, internal_format, width, height, border,
                         format, type, pixels);
}

}  // namespace

void frame_guard_install() {
  if (gtk_thread != std::thread::id()) return;
  if (!read_pixels_hook.find("epoxy_glReadPixels") ||
      !tex_image_2d_hook.find("epoxy_glTexImage2D")) {
    return;
  }
  gtk_thread = std::this_thread::get_id();
  read_pixels_hook.install(on_read_pixels);
  tex_image_2d_hook.install(on_tex_image_2d);
}
