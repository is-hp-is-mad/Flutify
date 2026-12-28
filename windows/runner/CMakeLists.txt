cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME} WIN32
  "audio_rhythm.cpp"
  "flutter_window.cpp"
  "jump_list.cpp"
  "main.cpp"
  "media_controls.cpp"
  "media_identity.cpp"
  "motion_video_plugin.cpp"
  "protocol_handler.cpp"
  "snap_layout.cpp"
  "super_screen.cpp"
  "super_screen_mirror.cpp"
  "super_screen_monitors.cpp"
  "super_screen_pipe.cpp"
  "system_proxy_windows.cpp"
  "taskbar_lyrics.cpp"
  "taskbar_lyrics_painter.cpp"
  "taskbar_lyrics_window.cpp"
  "taskbar_thumbnail.cpp"
  "taskbar_widget_locator.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "windows_trust_store.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Add preprocessor definitions for the build version.
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")

# Disable Windows macros that collide with C++ standard library functions.
target_compile_definitions(${BINARY_NAME} PRIVATE "NOMINMAX")

# Source files contain Chinese comments (UTF-8 without BOM); without this a
# Chinese-locale system reads them as GBK, and C4819 becomes an error under /WX
target_compile_options(${BINARY_NAME} PRIVATE "/utf-8")

# Add dependency libraries and include directories. Add any application-specific
# dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_link_libraries(${BINARY_NAME} PRIVATE "dwmapi.lib")
target_link_libraries(${BINARY_NAME} PRIVATE "crypt32.lib")
target_link_libraries(${BINARY_NAME} PRIVATE "winhttp.lib")
target_link_libraries(${BINARY_NAME} PRIVATE "advapi32.lib")
target_link_libraries(${BINARY_NAME} PRIVATE "shell32.lib" "propsys.lib")
# System media controls (SMTC) use C++/WinRT
target_link_libraries(${BINARY_NAME} PRIVATE "windowsapp.lib")
# Taskbar lyrics: GDI+ drawing, SHCreateMemStream for decoding covers, UI
# Automation for locating the widget
# Lyrics background rhythm: process loopback capture (ActivateAudioInterfaceAsync)
target_link_libraries(${BINARY_NAME} PRIVATE "mmdevapi.lib")
target_link_libraries(${BINARY_NAME} PRIVATE "gdiplus.lib" "shlwapi.lib" "ole32.lib" "oleaut32.lib" "uiautomationcore.lib")
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)
