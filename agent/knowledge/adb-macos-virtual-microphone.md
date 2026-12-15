# AnyDeck 手机麦克风扩展

## 安装与使用

设置 → 电脑扩展 → 手机麦克风 → 安装麦克风扩展。系统安装器经管理员确认将
`AnyDeckMicrophone.driver` 写到 `/Library/Audio/Plug-Ins/HAL`。回到设置自动检查，
也可手动刷新。文件存在但未加载时重启 Mac。停止共享后可通过 Finder 定位并删除驱动，再重启。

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
- Runner 的 Embed Native Dylibs 阶段构建双架构安装包放到 Resources。
  驱动使用 Xcode 签名身份，缺省 ad-hoc。可通过 ANYDECK_INSTALLER_IDENTITY 指定安装包签名。
  本地未签名的 pkg 未经公证，分发前需验证实际签名和系统安装策略。

## 定向回归

```bash
flutter test --no-pub test/device_auxiliary_test.dart test/virtual_camera_widget_test.dart
cargo test --locked --manifest-path rust/device_bridge/Cargo.toml stream::
tmp="$(mktemp -d)"
bash script/build_microphone.sh "$tmp"
pkgutil --expand-full "$tmp/AnyDeckMicrophone.pkg" "$tmp/pkg"
clang -Wall -Werror macos/Microphone/DriverTest.c -framework CoreAudio -framework CoreFoundation -o "$tmp/check"
"$tmp/check" "$tmp/pkg/Payload/AnyDeckMicrophone.driver"
```

模拟 HAL 测试覆盖工厂加载、输入枚举、错误包、混音、环绕、清空及欠载。
仍需管理员安装后确认系统声音输入列表、跨进程传输、会议录音、断线静音、长时间无线稳定性和卸载。
