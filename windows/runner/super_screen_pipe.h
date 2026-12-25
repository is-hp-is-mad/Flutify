#ifndef RUNNER_SUPER_SCREEN_PIPE_H_
#define RUNNER_SUPER_SCREEN_PIPE_H_

#include <windows.h>

#include <cstdint>
#include <vector>

// Messages over an anonymous pipe: the length, then the bytes. Both return
// false once the other process is gone.
bool WriteSuperScreenFrame(HANDLE pipe, const std::vector<uint8_t>& bytes);
bool ReadSuperScreenFrame(HANDLE pipe, std::vector<uint8_t>* bytes);

#endif  // RUNNER_SUPER_SCREEN_PIPE_H_
