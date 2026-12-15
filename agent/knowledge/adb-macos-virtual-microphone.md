# AnyDeck 手机麦克风扩展

## 安装与使用

设置 → 电脑扩展 → 手机麦克风 → 安装麦克风扩展。无需独立安装包。
系统管理员授权后将 App 内嵌的 `AnyDeckMicrophone.driver` 写到 `/Library/Audio/Plug-Ins/HAL`。
当内嵌 CFBundleVersion 高于已安装版本时显示更新。停止共享后，可在同一位置更新或卸载。
操作结束及回到设置时刷新状态，仍未加载或卸载后设备未消失时重启 Mac，不强制重启音频服务。

选择在线 Android 11+ 手机，先结束同一手机的本机监听，打开「提供给 Mac 应用」。
在会议软件选择 AnyDeck Microphone。开启即采集，即使没有会议应用在读也会持续到关闭、
断线、流异常或退出 AnyDeck。切换来源列表不会转接共享。重启不自动采集，不改变系统默认输入。

## 实现边界

- 主窗口 Riverpod 持有单个共享会话，监听继续使用页面级会话。安装和选择手机都不会启动采集。
- Rust 会话 6 复用会话 1 的 scrcpy 麦克风参数。每 20 ms 读取 960 帧 48 kHz 双声道
  PCM16，不创建 AudioQueue。按 UID `com.github.anydeck.microphone.input` 和可写属性
  `adm1` 识别驱动。Core Audio 自定义 CFData 属性承载 3840 字节，空包清除积压。
  此属性不返回音频，但其他本地 Core Audio 客户端也可能写入，不能作为可信身份来源。
- HAL 只发布单声道 Float32 输入，实时线程无锁读取有界环形缓冲，欠载补零，过载丢帧。
  不落盘，不依赖摄像头的系统扩展授权。没有消费者时丢弃音频。
- Runner 的 Embed Native Dylibs 阶段构建并校验双架构驱动，复制到 Contents/Resources。
  驱动沿用 Xcode 签名身份，缺省 ad-hoc。修改驱动时递增 Info.plist 中的整数 CFBundleVersion。
- `micOperationProvider` 在授权期间禁止重复操作与启动共享。通过有超时的 `osascript` 请求系统授权，
  AppleScript 对参数逐个引用，不收集密码。授权前验证签名并计算文件 SHA-256，授权后仅复制
  Info.plist、可执行文件和 CodeResources 到 HAL 下的临时目录，复核摘要和签名后替换。
  目标固定，更新与卸载检查 Bundle ID，替换失败恢复旧版。卸载仅删除驱动，旧 pkg 收据不参与状态判断。

## 定向回归

```bash
flutter test --no-pub test/microphone_driver_test.dart test/device_auxiliary_test.dart test/virtual_camera_widget_test.dart
cargo test --locked --manifest-path rust/device_bridge/Cargo.toml stream::
tmp="$(mktemp -d)"
bash script/build_microphone.sh "$tmp"
clang -Wall -Werror macos/Microphone/DriverTest.c -framework CoreAudio -framework CoreFoundation -o "$tmp/check"
"$tmp/check" "$tmp/AnyDeckMicrophone.driver"
```

驱动管理测试在临时目录运行，移除提权请求，覆盖路径引用、更新回滚与卸载。模拟 HAL 测试覆盖工厂加载、输入枚举、错误包、混音、环绕、清空及欠载。
仍需管理员安装后确认系统声音输入列表、跨进程传输、会议录音、断线静音、长时间无线稳定性和卸载。
