#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <algorithm>
#include <string>
#include <vector>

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

  // Held for as long as Ember or its widget runs. The installer looks for it
  // by this name (installer/ember.iss) and asks for Ember to be closed
  // before it replaces or removes the files. Windows lets go of it when the
  // process ends.
  ::CreateMutexW(nullptr, FALSE, L"EmberRunning-02463F36-DE8E-4766-969A-02174C173D6B");

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  // `ember.exe --widget` is the small desktop widget, not the main window.
  const bool widget =
      std::find(command_line_arguments.begin(), command_line_arguments.end(),
                "--widget") != command_line_arguments.end();
  const wchar_t kWidgetTitle[] = L"Ember widget";
  if (widget) {
    // One widget is enough: if it is already on the desktop, bring it to the
    // front and leave.
    if (HWND open =
            ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", kWidgetTitle)) {
      ::SetWindowPos(open, HWND_TOPMOST, 0, 0, 0, 0,
                     SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
      ::CoUninitialize();
      return EXIT_SUCCESS;
    }
  }

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project, widget);
  if (widget) {
    if (!window.CreateWidget(kWidgetTitle, Win32Window::Size(300, 176))) {
      return EXIT_FAILURE;
    }
  } else {
    Win32Window::Point origin(10, 10);
    Win32Window::Size size(1180, 780);
    if (!window.Create(L"Ember", origin, size)) {
      return EXIT_FAILURE;
    }
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
