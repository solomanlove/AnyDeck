# AnyDeck Linux x64 构建与验证

[Linux x64 Package](../../.github/workflows/linux-package.yml) 在 main、build/linux-actions 的相关文件推送时触发，也支持手动运行和其他工作流调用。工作流只读，不自行发布。选择通过 build 和 verify 的运行，下载 AnyDeck-linux-x64，解开外层 ZIP 后参考 [Linux 安装说明](../distribution/INSTALL-Linux.md)。便携版可执行以下命令。

```bash
sha256sum -c SHA256SUMS
tar -xzf AnyDeck-linux-x64.tar.gz
./bundle/any_deck
```

## 构建和运行条件

Ubuntu 24.04 x64 需要 GTK 3、Ayatana AppIndicator、SQLite、libmpv 和 OpenGL/EGL。GTK 运行时加载 libEGL.so.1，单独的 ldd 检查无法识别缺失的 EGL。工作流查询 .fvmrc 指定的 Flutter stable x64 并校验 SHA256，使用 pubspec.lock 安装依赖，关闭 macOS 私有 Share Core。应用目录中的 data 和 lib 必须与可执行文件一起保留。ADB 需要用户安装并配置，验证用的模拟命令不包含在发行包中。

## 验收和定位

1. 构建机运行 ADB 命令、设备状态更新、筛选和工作区导航测试。GTK 初始标题与 Flutter 本地化标题均为 AnyDeck。
2. [验证脚本](../../script/verify_linux.py) 在另一台 Ubuntu Runner 校验下载目录的 ELF 架构和动态依赖，在 D-Bus、Xvfb 与软件渲染环境下启动 Release。60 秒内应看到属于该进程的 AnyDeck 窗口，且程序须从模拟的 adb devices -l 取得序列号并读取该设备 SDK。持续观察 30 秒，退出或窗口消失即失败。临时 HOME 隔离偏好和工具，结束时回收程序进程组。
3. 在 AnyDeck-linux-verification 中核对 desktop.png、app.log 和 adb.log。模拟命令覆盖设备识别和属性查询，未覆盖真实 USB 权限、Wayland、音视频或持续连接。真机验收需使用已授权的 Android 设备，对照 `adb devices -l` 检查列表、进入工作区读取系统版本，再拔线确认离线变化。
4. 修改验证脚本时运行 `python3 -m unittest discover -s test/script -p test_linux_verification.py`，覆盖错误架构、缺库、错误序列号和仅执行枚举的失败情况。

## Linux 投屏与原生库

- CMake 在构建目录调用 Cargo，使用 rust-toolchain.toml、Cargo.lock 和 --no-default-features 构建 libanydeck_device_bridge.so。需要 FFmpeg 的 libavcodec、libavutil、libswscale 以及 ALSA 开发包。GTK Runner 和 Dart 共享 bundle/lib 内的动态库与句柄表。仅检查设备是否已投屏时无需加载 FFI。
- Rust 沿用 scrcpy 会话、控制回传和音频退避机制。Linux 使用 FFmpeg 软件解码 H.264，ALSA 以 48 kHz 双声道非阻塞播放。只发布最新 RGBA，渲染线程持有独立引用。每个 Engine 注册 anydeck/rust_texture，在有纹理时按帧计数通知，窗口销毁回收所属句柄。macOS 保留原有解码和音频后端。此处未开放虚拟设备、AirPlay 等 macOS 专属入口。
- [投屏验证](../../script/test_linux_mirror.sh) 单独构建测试入口，接入本机模拟的三路 Socket，读取真实 Flutter Texture 桌面截图中心的红色色值，检查控制回传和 ALSA 文件输出的 PCM 内容。测试入口与正式程序分开构建。真机仍需核对旋转、音画同步、静音、拔线、关闭子窗口回收和多窗口焦点。

## 桌面功能与界面验证

- Linux、macOS 和 Windows 共用导航、设备页和按页面显示的底栏。Linux 使用内嵌窗口控件和主题叠色，独立子窗口保留 GTK 系统按钮。便携版和 AppImage 分别在临时配置中验证浅色与深色，核对侧栏偏好、折叠导航及窄窗设置截图。
- Linux 使用同一份 Rust 动态库完成设备抽象层、性能采样、内置投屏、录屏及手机采集。投屏诊断检查动态库、纹理通道和内置服务资源。手机取景、快门、麦克风监听及剪贴板按设备版本开放，不提供系统虚拟设备驱动。
- 自启通过用户级 XDG 登录项保存，AppImage 记录原文件路径。系统通知通过当前会话的 D-Bus 服务发送，不支持操作按钮时来件沿用应用内提示。测试使用临时配置和独立总线。
- DLNA 接收使用独立 media_kit 子窗口，构建机安装 libmpv-dev，运行时使用系统 libmpv2。回环协议测试隔离播放窗口，局域网发现及实际媒体源仍需实机验证。

## 安装包和发布

[打包脚本](../../script/package_linux.sh) 使用 pubspec.yaml 版本构建 amd64 DEB，安装到 /opt/anydeck，并生成桌面菜单和 /usr/bin/anydeck。AppImage 使用固定 SHA256 的 Type 2 runtime 与 SquashFS，保留系统 GTK、libmpv、FFmpeg、ALSA 依赖。仅在一次性 Ubuntu Runner 使用[安装验证脚本](../../script/verify_linux_packages.sh)。脚本比对解包内容、启动便携版、解出的 AppRun 和已安装的 DEB，最后卸载检查残留。无 FUSE 的 CI 不覆盖挂载运行。

[正式版工作流](../../.github/workflows/release-macos.yml) 复用本流程。仅 v 开头的 Tag 触发发布任务，要求 macOS 双架构、Windows 和 Linux 均成功，同一运行的四份制品汇总为一份 SHA256SUMS。手动运行仅构建和验证。补发也须使用含 Linux 制品的成功运行，缺少任一安装包时停止，不替换历史版本。正式发布后仍按原规则核对中英文官网。
