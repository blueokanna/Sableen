#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#ifdef _DEBUG
#include <filesystem>
#endif

#include "flutter_window.h"
#include "utils.h"

#ifdef _DEBUG
namespace {
// media_kit 1.2.6 persists a pointer for Dart hot restarts, keyed only by PID.
// A new process can inherit a recycled PID, but never the previous allocation.
bool ClearMediaKitPointer() {
  std::error_code error;
  const auto temp = std::filesystem::temp_directory_path(error);
  if (error) return false;
  const auto marker =
      temp / (L"com.alexmercerind.media_kit.NativeReferenceHolder." +
              std::to_wstring(::GetCurrentProcessId()));
  return ::DeleteFileW(marker.c_str()) ||
         ::GetLastError() == ERROR_FILE_NOT_FOUND;
}
}  // namespace
#endif

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

#ifdef _DEBUG
  if (!ClearMediaKitPointer()) {
    ::OutputDebugStringW(L"Cannot clear stale media_kit debug pointer.\n");
    return EXIT_FAILURE;
  }
#endif

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"sableen", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
#ifdef _DEBUG
  ClearMediaKitPointer();
#endif
  return EXIT_SUCCESS;
}
