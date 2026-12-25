#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  // |widget| is true for the desktop widget's window, which can be placed,
  // dragged and closed from the app.
  // |hidden| is true for the USB screen's window, which is never shown.
  explicit FlutterWindow(const flutter::DartProject& project,
                         bool widget = false, bool hidden = false);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // Asks the app whether the window may close, bringing the window forward
  // so that the question can be seen. The app closes it with `close`.
  void AskToClose();

  // Tells the app that Windows is ending the session and waits, for a few
  // seconds at most, until it has let go of a held fan level.
  void SessionEnding();

  // Tells the app whether anybody is connected to this Windows session.
  void SessionChanged(bool connected);

  // The app holds a fan level: closing the window is asked about first.
  bool ask_before_close_ = false;

  // The app has agreed to close: the next WM_CLOSE goes through.
  bool closing_ = false;

  // Windows tells this window when the session is connected or left.
  bool session_notices_ = false;

  // The project to run.
  flutter::DartProject project_;

  // Whether this is the desktop widget's window.
  bool widget_ = false;

  // Whether this window stays unseen.
  bool hidden_ = false;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // What the app asks of its window, from the title bar's tint to closing it,
  // and what it is told about it: see lib/ui/window_frame.dart.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_channel_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
