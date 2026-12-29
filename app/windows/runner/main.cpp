#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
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

  flutter::DartProject project(L"data");
  // Flutter 3.50 recalculates every outstanding UIA text range synchronously
  // when a modal route removes the workbench semantics subtree. Keep MSAA
  // active and allow clients that need TextPattern to opt into the Ex bridge.
  wchar_t extended[2] = {};
  const bool use_extended =
      ::GetEnvironmentVariableW(L"ALULA_WINDOWS_IACCESSIBLEEX", extended, 2) == 1 &&
      extended[0] == L'1';
  project.set_accessibility_mode(use_extended
                                     ? flutter::AccessibilityMode::IAccessibleEx
                                     : flutter::AccessibilityMode::IAccessible);

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  int exit_code = EXIT_SUCCESS;
  {
    FlutterWindow window(project);
    Win32Window::Point origin(10, 10);
    Win32Window::Size size(1280, 720);
    if (!window.Create(L"alula_app", origin, size)) {
      exit_code = EXIT_FAILURE;
    } else {
      window.SetQuitOnClose(true);

      ::MSG msg;
      while (::GetMessage(&msg, nullptr, 0, 0)) {
        ::TranslateMessage(&msg);
        ::DispatchMessage(&msg);
      }
    }
  }

  ::CoUninitialize();
  return exit_code;
}
