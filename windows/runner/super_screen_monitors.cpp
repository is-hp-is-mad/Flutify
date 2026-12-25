#include "super_screen_monitors.h"

#include <map>
#include <utility>

#include "utils.h"

namespace {

// The names monitors give themselves ("DELL U2720Q"), by GDI device name.
// EnumDisplayDevices only knows the driver's name, usually "Generic PnP
// Monitor".
std::map<std::wstring, std::wstring> MonitorNames() {
  std::map<std::wstring, std::wstring> names;
  UINT32 path_count = 0;
  UINT32 mode_count = 0;
  if (GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS, &path_count,
                                  &mode_count) != ERROR_SUCCESS) {
    return names;
  }
  std::vector<DISPLAYCONFIG_PATH_INFO> paths(path_count);
  std::vector<DISPLAYCONFIG_MODE_INFO> modes(mode_count);
  if (QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, &path_count, paths.data(),
                         &mode_count, modes.data(),
                         nullptr) != ERROR_SUCCESS) {
    return names;
  }
  paths.resize(path_count);
  for (const auto& path : paths) {
    DISPLAYCONFIG_SOURCE_DEVICE_NAME source{};
    source.header.type = DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME;
    source.header.size = sizeof(source);
    source.header.adapterId = path.sourceInfo.adapterId;
    source.header.id = path.sourceInfo.id;
    DISPLAYCONFIG_TARGET_DEVICE_NAME target{};
    target.header.type = DISPLAYCONFIG_DEVICE_INFO_GET_TARGET_NAME;
    target.header.size = sizeof(target);
    target.header.adapterId = path.targetInfo.adapterId;
    target.header.id = path.targetInfo.id;
    if (DisplayConfigGetDeviceInfo(&source.header) == ERROR_SUCCESS &&
        DisplayConfigGetDeviceInfo(&target.header) == ERROR_SUCCESS &&
        target.monitorFriendlyDeviceName[0] != L'\0') {
      names[source.viewGdiDeviceName] = target.monitorFriendlyDeviceName;
    }
  }
  return names;
}

BOOL CALLBACK AddMonitor(HMONITOR handle, HDC, LPRECT, LPARAM param) {
  MONITORINFOEXW info{};
  info.cbSize = sizeof(info);
  if (!GetMonitorInfoW(handle, &info)) return TRUE;
  SuperScreenMonitor monitor{};
  monitor.handle = handle;
  monitor.device = info.szDevice;
  monitor.rect = info.rcMonitor;
  // The device interface name stays the same for one monitor on one port;
  // `\\.\DISPLAY2` can move to another monitor after a restart.
  DISPLAY_DEVICEW device{};
  device.cb = sizeof(device);
  if (EnumDisplayDevicesW(info.szDevice, 0, &device,
                          EDD_GET_DEVICE_INTERFACE_NAME)) {
    monitor.key = device.DeviceID;
    DISPLAY_DEVICEW friendly{};
    friendly.cb = sizeof(friendly);
    if (EnumDisplayDevicesW(info.szDevice, 0, &friendly, 0)) {
      monitor.name = Utf8FromUtf16(friendly.DeviceString);
    }
  }
  if (monitor.key.empty()) monitor.key = info.szDevice;
  monitor.id = Utf8FromUtf16(monitor.key.c_str());
  reinterpret_cast<std::vector<SuperScreenMonitor>*>(param)->push_back(std::move(monitor));
  return TRUE;
}

}  // namespace

std::vector<SuperScreenMonitor> SuperScreenMonitors() {
  std::vector<SuperScreenMonitor> monitors;
  EnumDisplayMonitors(nullptr, nullptr, AddMonitor,
                      reinterpret_cast<LPARAM>(&monitors));
  if (GetEnvironmentVariableW(L"ZZ_SPLIT", nullptr, 0) != 0) {  // ZZTEMP
    SuperScreenMonitor right = monitors[0];
    right.id = "zz-right";
    right.key = L"zz-right";
    right.name = "ZZ";
    right.handle = nullptr;
    const LONG middle = (right.rect.left + right.rect.right) / 2;
    monitors[0].rect.right = middle;
    right.rect.left = middle;
    monitors.push_back(right);
    return monitors;
  }
  const auto names = MonitorNames();
  for (SuperScreenMonitor& monitor : monitors) {
    const auto name = names.find(monitor.device);
    if (name != names.end()) {
      monitor.name = Utf8FromUtf16(name->second.c_str());
    }
  }
  return monitors;
}
