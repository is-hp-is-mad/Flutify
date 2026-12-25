#ifndef RUNNER_SUPER_SCREEN_MIRROR_H_
#define RUNNER_SUPER_SCREEN_MIRROR_H_

#include <optional>
#include <string>
#include <vector>

// Followed by the id of the monitor.
constexpr wchar_t kSuperScreenMirrorSwitch[] = L"--super-screen-mirror=";
// Followed by the handles to read from and to write to, with a comma between.
constexpr wchar_t kSuperScreenPipesSwitch[] = L"--super-screen-pipes=";

// Super lyrics on one other monitor, in a process of its own that the app
// starts (see super_screen.h).
//
// Returns the exit code when [arguments] ask for that, otherwise nothing.
std::optional<int> RunSuperScreenMirror(
    const std::vector<std::string>& arguments);

#endif  // RUNNER_SUPER_SCREEN_MIRROR_H_
