#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"

extern "C" void gmtpc_apply_hotkeys_on_ui_thread(HWND hwnd);
extern "C" void gmtpc_on_wm_hotkey(int id);
#include "desktop_multi_window/desktop_multi_window_plugin.h"

extern "C" void __stdcall gmtpc_attach_minibar_subclass(HWND hwnd);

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
  DesktopMultiWindowSetWindowCreatedCallback([](void* controller) {
    auto* flutter_view_controller =
        reinterpret_cast<flutter::FlutterViewController*>(controller);
    auto* registry = flutter_view_controller->engine();
    RegisterPlugins(registry);
    if (flutter_view_controller->view()) {
      HWND child_view = flutter_view_controller->view()->GetNativeWindow();
      HWND parent_wnd = child_view ? GetParent(child_view) : nullptr;
      if (parent_wnd) {
        gmtpc_attach_minibar_subclass(parent_wnd);
      }
    }
  });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (GetHandle()) {
    UnregisterHotKey(GetHandle(), 1);
    UnregisterHotKey(GetHandle(), 2);
    UnregisterHotKey(GetHandle(), 3);
  }
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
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
    case WM_APP + 0x55:
      SetWindowDisplayAffinity(hwnd, wparam ? 0x11 : 0x00);
      return 0;
    case WM_APP + 0x56:
      gmtpc_apply_hotkeys_on_ui_thread(hwnd);
      return 0;
    case WM_HOTKEY:
      gmtpc_on_wm_hotkey(static_cast<int>(wparam));
      return 0;
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
