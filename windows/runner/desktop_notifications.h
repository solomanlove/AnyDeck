#pragma once

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>

#include <memory>

// Windows 通知的 WinRT 回调与 Flutter 引擎线程隔离。
class DesktopNotifications {
 public:
  static constexpr UINT kDispatch = WM_APP + 0x314;
  DesktopNotifications(HWND window, flutter::BinaryMessenger* messenger);
  ~DesktopNotifications();
  void Dispatch();

 private:
  struct State;
  HWND window_;
  std::shared_ptr<State> state_;
  flutter::MethodChannel<flutter::EncodableValue> channel_;
  bool ready_ = false;
};
