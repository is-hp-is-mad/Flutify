#include "super_screen_pipe.h"

namespace {

// Far above any cover image; anything longer means the stream is broken.
constexpr DWORD kMaxLength = 64 << 20;

bool WriteAll(HANDLE pipe, const void* data, DWORD length) {
  const auto* bytes = static_cast<const uint8_t*>(data);
  while (length > 0) {
    DWORD written = 0;
    if (!WriteFile(pipe, bytes, length, &written, nullptr)) return false;
    bytes += written;
    length -= written;
  }
  return true;
}

bool ReadAll(HANDLE pipe, void* data, DWORD length) {
  auto* bytes = static_cast<uint8_t*>(data);
  while (length > 0) {
    DWORD read = 0;
    if (!ReadFile(pipe, bytes, length, &read, nullptr) || read == 0) {
      return false;
    }
    bytes += read;
    length -= read;
  }
  return true;
}

}  // namespace

bool WriteSuperScreenFrame(HANDLE pipe, const std::vector<uint8_t>& bytes) {
  const DWORD length = static_cast<DWORD>(bytes.size());
  return WriteAll(pipe, &length, sizeof(length)) &&
         WriteAll(pipe, bytes.data(), length);
}

bool ReadSuperScreenFrame(HANDLE pipe, std::vector<uint8_t>* bytes) {
  DWORD length = 0;
  if (!ReadAll(pipe, &length, sizeof(length)) || length > kMaxLength) {
    return false;
  }
  bytes->resize(length);
  return ReadAll(pipe, bytes->data(), length);
}
