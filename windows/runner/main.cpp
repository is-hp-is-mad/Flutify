#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "media_identity.h"
#include "protocol_handler.h"
#include "super_screen_mirror.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  // Super lyrics on another monitor: only draws, in a process of its own
  if (const auto exit_code = RunSuperScreenMirror(command_line_arguments)) {
    return *exit_code;
  }

  // Set the app user model ID: SMTC (taskbar/lock-screen media card, volume
  // flyout) uses it to show the app name; otherwise Windows shows `未知应用`.
  // Works together with the version info (FileDescription) in Runner.rc.
  media_identity::RegisterProcess();

  flutter::DartProject project(L"data");

  const std::string link =
      protocol_handler::FindLinkArgument(command_line_arguments);

  // Already running: hand the link to that window and activate it instead of
  // starting a second instance
  if (protocol_handler::ForwardToRunningInstance(link)) {
    ::CoUninitialize();
    return EXIT_SUCCESS;
  }
  protocol_handler::RegisterHandler();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  window.SetInitialLink(link);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Flutify", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  // Window-close cleanup (saving playback position, etc.) is already done in the
  // close hook of DesktopWindow on the Dart side.
  // Destroy the window and engine first (releasing WinRT objects such as SMTC),
  // then uninitialize COM.
  window.Destroy();
  ::CoUninitialize();

  // End the process directly: on a normal exit the process waits for the Dart
  // VM's thread pool to wind down (in-flight network requests, etc.), which in
  // testing hangs for another 5–12 seconds. By now the engine is released and
  // everything worth saving is on disk, so there is nothing to wait for.
  ::TerminateProcess(::GetCurrentProcess(), EXIT_SUCCESS);
  return EXIT_SUCCESS;
}
