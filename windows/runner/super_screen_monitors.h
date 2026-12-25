#ifndef RUNNER_SUPER_SCREEN_MONITORS_H_
#define RUNNER_SUPER_SCREEN_MONITORS_H_

#include <windows.h>

#include <string>
#include <vector>

struct SuperScreenMonitor {
  HMONITOR handle;
  std::wstring device;
  std::string id;
  // The same as `id`, for command lines.
  std::wstring key;
  std::string name;
  RECT rect;
};

std::vector<SuperScreenMonitor> SuperScreenMonitors();

#endif  // RUNNER_SUPER_SCREEN_MONITORS_H_
