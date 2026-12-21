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

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  // Flutter 3.47 draws a Windows app with Impeller unless it is told not to,
  // and on Windows Impeller still starts and draws slower than Skia, the
  // renderer before it (flutter/flutter#191860, #191353). So the window is
  // drawn with Skia. Started with `--impeller` it is drawn with Impeller,
  // to compare the two on one build; Dart never sees that argument.
  const auto impeller_argument =
      std::find(command_line_arguments.begin(), command_line_arguments.end(),
                "--impeller");
  const bool impeller = impeller_argument != command_line_arguments.end();
  if (impeller) command_line_arguments.erase(impeller_argument);
  project.set_impeller_switch(impeller ? flutter::ImpellerSwitch::Enabled
                                       : flutter::ImpellerSwitch::Disabled);

  // `ember.exe --widget` is the small desktop widget, not the main window.
  const bool widget =
      std::find(command_line_arguments.begin(), command_line_arguments.end(),
                "--widget") != command_line_arguments.end();
  const wchar_t kWidgetTitle[] = L"Ember widget";

  // `ember.exe --screen` keeps the small USB screen up to date. It has a
  // window only so that it can be found and asked to close; the window is
  // never shown.
  const bool screen =
      std::find(command_line_arguments.begin(), command_line_arguments.end(),
                "--screen") != command_line_arguments.end();
  const wchar_t kScreenTitle[] = L"Ember screen";
  if (screen &&
      ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", kScreenTitle) != nullptr) {
    // One is enough, and it is already running.
    ::CoUninitialize();
    return EXIT_SUCCESS;
  }

  // Held for as long as Ember or its widget runs. The installer looks for it
  // by this name (installer/ember.iss) and asks for Ember to be closed
  // before it replaces or removes the files. Windows lets go of it when the
  // process ends. The screen part does not hold it: nobody can see it to
  // close it, so the installer closes it itself.
  if (!screen) {
    ::CreateMutexW(nullptr, FALSE,
                   L"EmberRunning-02463F36-DE8E-4766-969A-02174C173D6B");
  }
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

  FlutterWindow window(project, widget, screen);
  if (screen) {
    if (!window.Create(kScreenTitle, Win32Window::Point(0, 0),
                       Win32Window::Size(480, 320))) {
      return EXIT_FAILURE;
    }
  } else if (widget) {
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
