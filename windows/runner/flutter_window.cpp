#include "flutter_window.h"

#include <wtsapi32.h>

#include <cstdint>
#include <memory>
#include <optional>
#include <variant>

#include <flutter/method_result_functions.h>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"

namespace {

// A whole number sent from the app, whichever width it travelled in.
std::optional<int64_t> AsInteger(const flutter::EncodableValue& value) {
  if (const auto* narrow = std::get_if<int32_t>(&value)) {
    return *narrow;
  }
  if (const auto* wide = std::get_if<int64_t>(&value)) {
    return *wide;
  }
  return std::nullopt;
}

// How long the end of a session waits for the app. Windows itself gives a
// program about five seconds before it ends it.
constexpr ULONGLONG kEndPatience = 4000;

// Whether somebody is connected to this session, at the computer or from
// somewhere else. When Windows does not say, somebody is.
bool SessionConnected() {
  wchar_t* buffer = nullptr;
  DWORD bytes = 0;
  bool connected = true;
  if (::WTSQuerySessionInformationW(WTS_CURRENT_SERVER_HANDLE,
                                    WTS_CURRENT_SESSION, WTSConnectState,
                                    &buffer, &bytes)) {
    if (bytes >= sizeof(int)) {
      connected = *reinterpret_cast<const int*>(buffer) != WTSDisconnected;
    }
    ::WTSFreeMemory(buffer);
  }
  return connected;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project, bool widget,
                             bool hidden)
    : project_(project), widget_(widget), hidden_(hidden) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "ember/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "setDark") {
          const auto* dark = std::get_if<bool>(call.arguments());
          if (dark == nullptr) {
            result->Error("bad_argument", "setDark expects a bool");
            return;
          }
          SetDarkMode(*dark);
          result->Success();
        } else if (widget_ && call.method_name() == "place") {
          // Put the widget back where it was left, if that is still on a
          // screen.
          const auto* at =
              std::get_if<flutter::EncodableList>(call.arguments());
          std::optional<int64_t> x, y;
          if (at != nullptr && at->size() == 2) {
            x = AsInteger((*at)[0]);
            y = AsInteger((*at)[1]);
          }
          if (!x || !y) {
            result->Error("bad_argument", "place expects two whole numbers");
            return;
          }
          HWND window = GetHandle();
          RECT frame;
          if (window == nullptr || !GetWindowRect(window, &frame)) {
            result->Success(flutter::EncodableValue(false));
            return;
          }
          const LONG width = frame.right - frame.left;
          const LONG height = frame.bottom - frame.top;
          const POINT centre = {static_cast<LONG>(*x) + width / 2,
                                static_cast<LONG>(*y) + height / 2};
          if (*x < -100000 || *x > 100000 || *y < -100000 || *y > 100000 ||
              MonitorFromPoint(centre, MONITOR_DEFAULTTONULL) == nullptr) {
            result->Success(flutter::EncodableValue(false));
            return;
          }
          SetWindowPos(window, nullptr, static_cast<int>(*x),
                       static_cast<int>(*y), 0, 0,
                       SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
          result->Success(flutter::EncodableValue(true));
        } else if (widget_ && call.method_name() == "drag") {
          // Hand the mouse to Windows to move the window, as a title bar
          // would. This returns when the person lets go.
          HWND window = GetHandle();
          if (window == nullptr) {
            result->Success();
            return;
          }
          ReleaseCapture();
          SendMessage(window, WM_SYSCOMMAND, SC_MOVE | HTCAPTION, 0);
          RECT frame;
          window = GetHandle();
          if (window == nullptr || !GetWindowRect(window, &frame)) {
            result->Success();
            return;
          }
          result->Success(flutter::EncodableValue(flutter::EncodableList{
              flutter::EncodableValue(static_cast<int32_t>(frame.left)),
              flutter::EncodableValue(static_cast<int32_t>(frame.top))}));
        } else if (call.method_name() == "sessionConnected") {
          result->Success(flutter::EncodableValue(SessionConnected()));
        } else if (call.method_name() == "askBeforeClose") {
          const auto* ask = std::get_if<bool>(call.arguments());
          if (ask == nullptr) {
            result->Error("bad_argument", "askBeforeClose expects a bool");
            return;
          }
          ask_before_close_ = *ask;
          result->Success();
        } else if (call.method_name() == "close") {
          closing_ = true;
          result->Success();
          if (HWND window = GetHandle()) {
            PostMessage(window, WM_CLOSE, 0, 0);
          }
        } else {
          result->NotImplemented();
        }
      });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  // The USB screen goes on while nobody is connected, so it is not told.
  if (!hidden_) {
    session_notices_ = ::WTSRegisterSessionNotification(
                           GetHandle(), NOTIFY_FOR_THIS_SESSION) != FALSE;
  }

  // The USB screen's window draws nothing and is never shown.
  if (hidden_) {
    return true;
  }

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::AskToClose() {
  HWND window = GetHandle();
  if (::IsIconic(window)) {
    ::ShowWindow(window, SW_RESTORE);
  }
  ::SetForegroundWindow(window);
  window_channel_->InvokeMethod(
      "closeAsked", nullptr,
      std::make_unique<
          flutter::MethodResultFunctions<flutter::EncodableValue>>(
          nullptr, nullptr, [this]() {
            // Nobody in the app answers for this: close as usual.
            closing_ = true;
            if (HWND open = GetHandle()) {
              ::PostMessage(open, WM_CLOSE, 0, 0);
            }
          }));
}

void FlutterWindow::SessionEnding() {
  auto done = std::make_shared<bool>(false);
  const auto finish = [done]() { *done = true; };
  window_channel_->InvokeMethod(
      "sessionEnding", nullptr,
      std::make_unique<
          flutter::MethodResultFunctions<flutter::EncodableValue>>(
          [finish](const flutter::EncodableValue*) { finish(); },
          [finish](const std::string&, const std::string&,
                   const flutter::EncodableValue*) { finish(); },
          finish));
  // The app's own code runs on this thread, from its messages: they have to
  // go on being handled while this waits. Windows may end the process as
  // soon as this message has been answered.
  const ULONGLONG until = ::GetTickCount64() + kEndPatience;
  while (!*done) {
    const ULONGLONG now = ::GetTickCount64();
    if (now >= until) break;
    ::MsgWaitForMultipleObjectsEx(0, nullptr, static_cast<DWORD>(until - now),
                                  QS_ALLINPUT, MWMO_INPUTAVAILABLE);
    MSG message;
    while (!*done && ::PeekMessage(&message, nullptr, 0, 0, PM_REMOVE)) {
      if (message.message == WM_QUIT) {
        ::PostQuitMessage(static_cast<int>(message.wParam));
        return;
      }
      ::TranslateMessage(&message);
      ::DispatchMessage(&message);
    }
  }
}

void FlutterWindow::SessionChanged(bool connected) {
  window_channel_->InvokeMethod(
      "session", std::make_unique<flutter::EncodableValue>(connected));
}

void FlutterWindow::OnDestroy() {
  if (session_notices_) {
    session_notices_ = false;
    ::WTSUnRegisterSessionNotification(GetHandle());
  }
  window_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Before Flutter: its engine passes WM_CLOSE on to the app only when it
  // finds no other top-level window in the process, and other programs and
  // Windows itself can put one there. While a fan level is held the window
  // must not close unasked, so the runner asks by itself.
  if (window_channel_) {
    switch (message) {
      case WM_CLOSE:
        if (ask_before_close_ && !closing_) {
          AskToClose();
          return 0;
        }
        break;
      case WM_ENDSESSION:
        // wparam is false when another program stopped the session's end.
        if (wparam && ask_before_close_) {
          SessionEnding();
          return 0;
        }
        break;
      case WM_WTSSESSION_CHANGE:
        switch (wparam) {
          case WTS_CONSOLE_CONNECT:
          case WTS_REMOTE_CONNECT:
          case WTS_SESSION_LOGON:
          case WTS_SESSION_UNLOCK:
            SessionChanged(true);
            break;
          case WTS_CONSOLE_DISCONNECT:
          case WTS_REMOTE_DISCONNECT:
            SessionChanged(false);
            break;
        }
        break;
    }
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
