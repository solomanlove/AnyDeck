#include "flutter_window.h"

#include <optional>
#include <string>
#include <variant>
#include <windows.h>

#include "flutter/generated_plugin_registrant.h"
#include "desktop_multi_window/desktop_multi_window_plugin.h"
#include "utils.h"
#include "rust_texture_plugin.h"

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
  RegisterRustTextures(flutter_controller_->engine());
  DesktopMultiWindowSetWindowCreatedCallback([](void* view_controller) {
    // desktop_multi_window 传入子窗口控制器，插件注册需要它持有的引擎。
    auto* controller = static_cast<flutter::FlutterViewController*>(view_controller);
    RegisterPlugins(controller->engine());
    RegisterRustTextures(controller->engine());
  });
  notifications_ = std::make_unique<DesktopNotifications>(
      GetHandle(), flutter_controller_->engine()->messenger());
  network_ = std::make_unique<HostNetwork>(flutter_controller_->engine()->messenger());
  settings_ = std::make_unique<DesktopSettings>(
      GetHandle(), flutter_controller_->engine()->messenger());
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "any_deck/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "setMainWindowHotKey") {
          result->Success(flutter::EncodableValue(settings_->Bind(call.arguments())));
          return;
        }
        if (call.method_name() != "setWindowTitle") {
          result->NotImplemented();
          return;
        }
        const auto* title = std::get_if<std::string>(call.arguments());
        if (title == nullptr) {
          result->Error("invalid_argument",
                        "setWindowTitle requires a string title");
          return;
        }
        ::SetWindowText(GetHandle(), Utf16FromUtf8(*title).c_str());
        result->Success();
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
  notifications_.reset();
  network_.reset();
  settings_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }
  window_channel_ = nullptr;

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == DesktopNotifications::kDispatch && notifications_) {
    notifications_->Dispatch();
    return 0;
  }
  if (message == WM_HOTKEY && settings_ && settings_->OnHotKey(wparam)) {
    return 0;
  }
  // 无系统标题的主窗口仍有缩放边框。交给 Win32 按当前 DPI 计算左右下三边
  // （最大化时保留四边避免客户区超出工作区）；常态下恢复 top，消除顶部非客户区白条。
  if (message == WM_NCCALCSIZE &&
      (GetWindowLong(hwnd, GWL_STYLE) & WS_THICKFRAME)) {
    if (wparam == TRUE) {
      auto* params = reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam);
      const LONG original_top = params->rgrc[0].top;
      const LRESULT result = DefWindowProc(hwnd, message, wparam, lparam);
      if (result == 0 && !IsZoomed(hwnd)) {
        params->rgrc[0].top = original_top;
      }
      return result;
    }
    return DefWindowProc(hwnd, message, wparam, lparam);
  }

  // WS_POPUP 默认可能按整块屏幕最大化。按当前显示器工作区反算外框，
  // 再让插件继续处理 Dart 配置的最小和最大拖动尺寸。
  if (message == WM_GETMINMAXINFO) {
    const auto style = static_cast<DWORD>(GetWindowLong(hwnd, GWL_STYLE));
    const auto monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
    MONITORINFO info{};
    info.cbSize = sizeof(info);
    if ((style & WS_THICKFRAME) && GetMonitorInfo(monitor, &info)) {
      RECT frame = info.rcWork;
      const auto ex_style = static_cast<DWORD>(GetWindowLong(hwnd, GWL_EXSTYLE));
      if (AdjustWindowRectExForDpi(&frame, style, FALSE, ex_style,
                                   GetDpiForWindow(hwnd))) {
        auto* limits = reinterpret_cast<MINMAXINFO*>(lparam);
        limits->ptMaxPosition = {frame.left - info.rcMonitor.left,
                                 frame.top - info.rcMonitor.top};
        limits->ptMaxSize = {frame.right - frame.left, frame.bottom - frame.top};
      }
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
