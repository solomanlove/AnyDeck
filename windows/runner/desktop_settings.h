#pragma once

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>

// 登录项和全局快捷键仅随主窗口注册，子引擎通过设置广播同步。
class DesktopSettings {
 public:
  DesktopSettings(HWND window, flutter::BinaryMessenger* messenger);
  ~DesktopSettings();
  bool Bind(const flutter::EncodableValue* arguments);
  bool OnHotKey(WPARAM id) const;

 private:
  HWND window_;
  flutter::MethodChannel<flutter::EncodableValue> startup_;
  int id_ = 0;
  UINT modifiers_ = 0;
  UINT key_ = 0;
};
