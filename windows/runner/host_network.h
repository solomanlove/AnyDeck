#pragma once
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

// 主引擎按需读取本机网卡，保持与现有网络快照通道一致。
class HostNetwork {
 public:
  explicit HostNetwork(flutter::BinaryMessenger* messenger);
  ~HostNetwork();

 private:
  flutter::MethodChannel<flutter::EncodableValue> channel_;
};
