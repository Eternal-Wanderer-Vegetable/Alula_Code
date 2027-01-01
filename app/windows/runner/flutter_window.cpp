#include "flutter_window.h"

#include <commctrl.h>
#include <dxgi.h>
#include <imm.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <cstdint>
#include <optional>
#include <variant>

#include "desktop_multi_window/desktop_multi_window_plugin.h"
#include "flutter/generated_plugin_registrant.h"
#include "hold_input.h"
#include "notification_accessibility.h"
#include "system_wide_keybindings.h"

namespace {

// The Windows runner owns one workbench window. The multi-window callback is
// a C function pointer, so the auxiliary engines read its current handle here.
HWND main_workbench_window = nullptr;

// Nativeapi can veto SC_CLOSE but treats a direct WM_CLOSE as a
// non-cancelable notification. Route both through the workbench save prompt.
LRESULT CALLBACK GuardWindowClose(HWND host, UINT message, WPARAM wparam,
                                  LPARAM lparam, UINT_PTR id, DWORD_PTR data) {
  if (message == WM_CLOSE) {
    flutter::MethodChannel<flutter::EncodableValue> channel(
        reinterpret_cast<flutter::BinaryMessenger*>(data), "alula/window_host",
        &flutter::StandardMethodCodec::GetInstance());
    channel.InvokeMethod("closeRequested", nullptr);
    return 0;
  }
  if (message == WM_NCDESTROY) {
    RemoveWindowSubclass(host, GuardWindowClose, id);
  }
  return DefSubclassProc(host, message, wparam, lparam);
}

// Flutter 3.50.3 commits the last preedit on WM_IME_ENDCOMPOSITION.
// Some Windows IMEs end a cancelled composition without first sending
// WM_IME_COMPOSITION(0). Supply that missing clear only for a terminal.
// The subclass ref data tracks an outstanding preedit, never user text.
LRESULT CALLBACK TerminalImeProc(HWND view, UINT message, WPARAM wparam,
                                 LPARAM lparam, UINT_PTR id, DWORD_PTR pending) {
  if (message == WM_NCDESTROY) {
    RemoveWindowSubclass(view, TerminalImeProc, id);
  } else if (message == WM_IME_STARTCOMPOSITION) {
    SetWindowSubclass(view, TerminalImeProc, id, 0);
  } else if (message == WM_IME_COMPOSITION) {
    // A result and the next preedit can share a single message.
    if (lparam & GCS_COMPSTR) {
      SetWindowSubclass(view, TerminalImeProc, id, 1);
    } else if (lparam == 0 || (lparam & GCS_RESULTSTR)) {
      SetWindowSubclass(view, TerminalImeProc, id, 0);
    }
  } else if (message == WM_IME_ENDCOMPOSITION && pending) {
    SetWindowSubclass(view, TerminalImeProc, id, 0);
    DefSubclassProc(view, WM_IME_COMPOSITION, 0, 0);
  }
  return DefSubclassProc(view, message, wparam, lparam);
}

// Each engine can start while a different window still has focus.
void RegisterWindowHostChannel(flutter::FlutterViewController& controller) {
  const HWND view = controller.view()->GetNativeWindow();
  const HWND host = GetAncestor(view, GA_ROOT);
  auto* messenger = controller.engine()->messenger();
  flutter::MethodChannel<flutter::EncodableValue> renderer(
      messenger, "alula/terminal_renderer",
      &flutter::StandardMethodCodec::GetInstance());
  renderer.SetMethodCallHandler(
      [engine = controller.engine()](const auto& call, auto result) {
        if (call.method_name() != "adapter") {
          result->NotImplemented();
          return;
        }
        // Query this engine, never an arbitrary adapter installed on the PC.
        IDXGIAdapter* adapter = nullptr;
        if (!engine->GetGraphicsAdapter(&adapter) || !adapter) {
          result->Success();
          return;
        }
        DXGI_ADAPTER_DESC description{};
        const auto status = adapter->GetDesc(&description);
        adapter->Release();
        // WARP reports the Microsoft Basic Render Driver vendor/device ID.
        if (FAILED(status) ||
            (description.VendorId == 0x1414 && description.DeviceId == 0x008c)) {
          result->Success();
          return;
        }
        char name[512]{};
        if (!WideCharToMultiByte(CP_UTF8, 0, description.Description, -1,
                                 name, sizeof(name), nullptr, nullptr)) {
          result->Success();
          return;
        }
        result->Success(flutter::EncodableValue(std::string(name)));
      });
  flutter::MethodChannel<flutter::EncodableValue> channel(
      messenger, "alula/window_host",
      &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler(
      [view, host, messenger](const auto& call, auto result) {
        if (!IsWindow(host) || !IsChild(host, view)) {
          result->Error("window-unavailable", "No attached host window");
          return;
        }
        if (call.method_name() == "getHandle") {
          result->Success(flutter::EncodableValue(reinterpret_cast<int64_t>(host)));
        } else if (call.method_name() == "setTerminalIme") {
          const auto* active = std::get_if<bool>(call.arguments());
          if (!active) {
            result->Error("invalid-arguments", "Expected a boolean");
            return;
          }
          if (*active) {
            if (!SetWindowSubclass(view, TerminalImeProc, 1, 0)) {
              result->Error("terminal-ime", "Unable to observe IME cancellation");
              return;
            }
          } else {
            RemoveWindowSubclass(view, TerminalImeProc, 1);
          }
          result->Success();
        } else if (call.method_name() == "setPreventClose") {
          const auto* prevent = std::get_if<bool>(call.arguments());
          if (!prevent) {
            result->Error("invalid-arguments", "Expected a boolean");
            return;
          }
          if (*prevent) {
            if (!SetWindowSubclass(host, GuardWindowClose, 1,
                                   reinterpret_cast<DWORD_PTR>(messenger))) {
              result->Error("close-guard", "Unable to intercept WM_CLOSE");
              return;
            }
          } else {
            RemoveWindowSubclass(host, GuardWindowClose, 1);
          }
          result->Success();
        } else {
          result->NotImplemented();
        }
      });
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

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
  RegisterNotificationAccessibilityChannel(*flutter_controller_);
  RegisterHoldInputChannel(*flutter_controller_);
  system_wide_keybindings_ = std::make_unique<WindowsSystemWideKeybindings>(
      GetHandle(), flutter_controller_->engine()->messenger());
  flutter::MethodChannel<flutter::EncodableValue> drag_input_channel(
      flutter_controller_->engine()->messenger(), "alula/drag_input",
      &flutter::StandardMethodCodec::GetInstance());
  drag_input_channel.SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() == "splitTogglePressed") {
      result->Success(flutter::EncodableValue(GetAsyncKeyState(VK_MENU) < 0));
      return;
    }
    result->NotImplemented();
  });
  main_workbench_window = GetHandle();
  DesktopMultiWindowSetWindowCreatedCallback([](void* controller) {
    auto* view_controller =
        reinterpret_cast<flutter::FlutterViewController*>(controller);
    RegisterPlugins(view_controller->engine());
    RegisterHoldInputChannel(*view_controller);
    RegisterWindowHostChannel(*view_controller);
    const HWND source_view = view_controller->view()->GetNativeWindow();
    flutter::MethodChannel<flutter::EncodableValue> close_focus_channel(
        view_controller->engine()->messenger(), "alula/auxiliary_close_focus",
        &flutter::StandardMethodCodec::GetInstance());
    close_focus_channel.SetMethodCallHandler(
        [source_view](const auto& call, auto result) {
          if (call.method_name() != "restoreMainIfSourceForeground") {
            result->NotImplemented();
            return;
          }
          const HWND source = GetAncestor(source_view, GA_ROOT);
          const HWND target = main_workbench_window;
          if (source && source != target && IsWindowVisible(target) &&
              !IsIconic(target) && GetForegroundWindow() == source) {
            SetForegroundWindow(target);
          }
          result->Success();
        });
  });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  RegisterWindowHostChannel(*flutter_controller_);

  flutter::MethodChannel<flutter::EncodableValue> peek_input_channel(
      flutter_controller_->engine()->messenger(), "alula/peek_input",
      &flutter::StandardMethodCodec::GetInstance());
  peek_input_channel.SetMethodCallHandler(
      [this](const auto& call, auto result) {
        if (call.method_name() != "setReadOnlyFocus") {
          result->NotImplemented();
          return;
        }
        const auto* focused = std::get_if<bool>(call.arguments());
        if (!focused) {
          result->Error("invalid-arguments", "Expected a boolean");
          return;
        }
        SetReadOnlyPeekFocus(*focused);
        result->Success();
      });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::SetReadOnlyPeekFocus(bool focused) {
  const HWND view = flutter_controller_->view()->GetNativeWindow();
  if (focused && !peek_input_context_) {
    // The read-only pane has no text input client to complete composition.
    peek_input_context_ = ImmAssociateContext(view, nullptr);
  } else if (!focused && peek_input_context_) {
    ImmAssociateContext(view, peek_input_context_);
    peek_input_context_ = nullptr;
  }
}

void FlutterWindow::OnDestroy() {
  main_workbench_window = nullptr;
  system_wide_keybindings_.reset();
  if (flutter_controller_) {
    SetReadOnlyPeekFocus(false);
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_HOTKEY && system_wide_keybindings_ &&
      system_wide_keybindings_->HandleHotkey(wparam, lparam)) {
    return 0;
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
