# AnyDeck 🚀

[![License](https://img.shields.io/badge/License-Apache--2.0-blue.svg)](LICENSE)
[![Flutter](https://img.shields.io/badge/Flutter-3.50.0-blue.svg?logo=flutter)](https://flutter.dev)
[![Platform](https://img.shields.io/badge/Platform-macOS%20%7C%20Windows%20%7C%20Linux-lightgrey.svg)](#)

[English Version](README.md) | **简体中文**

AnyDeck 是一个基于 Flutter Desktop 开发的轻量级 Android 调试与辅助工具箱。它将日常 Android 开发和 QA 测试中频繁使用的 ADB 命令及 Scrcpy 投屏功能整合到一个直观的图形界面中，旨在减少重复的手工 CLI 输入，提升多设备联调效率。

---

## 更新日志

- 2026-12-19 · 本机 IP、网络详情和服务与诊断底栏仅在设备管理、投屏接收、文件互传、主页和网络显示，其他页面的内容可延伸至窗口底部。
- 2026-12-17 · iOS 设备仅通过 Wi-Fi 连接时，连续消失 30 秒后才显示离线。同一设备 5 分钟内只提醒一次 Wi-Fi 连接，减少短暂断线造成的列表闪动和重复通知。

## 📷 界面截图与演示 (Screenshots & Demos)

| 设备概览 (Overview) | 设备控制 (Device Control) | 设备列表 (Device List) |
| :---: | :---: | :---: |
| ![设备概览](docs/screenshots/home.png) | ![设备控制](docs/screenshots/control.png) | ![设备列表](docs/screenshots/devices.png) |
| 屏幕投影 (Screen Mirroring) | 应用管理 (Application Manager) | 文件管理器 (File Manager) |
| ![屏幕投影](docs/screenshots/mirror.png) | ![应用管理](docs/screenshots/Apps.png) | ![文件管理器](docs/screenshots/files.png) |
| 实时日志 (Live Logcat) | 性能监控 (Performance Monitor) | 进程管理 (Process Manager) |
| ![实时日志](docs/screenshots/logcat.png) | ![性能监控](docs/screenshots/performance.png) | ![进程管理](docs/screenshots/process.png) |

---

## ✨ 核心特性 (Features)

「设置 → 关于 → 自动更新」默认开启。首次进入首页时会检查最新稳定版，并在后台下载适用的更新包。关闭开关后，仍可点击「检查更新」手动更新。发现新版时弹窗展示已安装版本、目标版本与官方发布说明。点「稍后」可从「设置 → 关于 → 版本号」的圆点找回更新。

在 macOS 的「设置 → 关于」点击「检查更新」。发现新版后，AnyDeck 自动下载对应架构的 ZIP 并校验 SHA-256，关闭弹窗后下载会继续。网络中断后可点击「继续下载」。退出 AnyDeck 后，下次启用自动更新进入首页，或手动检查更新时，可从已保存的位置继续下载同一更新包。服务器不支持续传时会重新下载整包。校验完成后点击「重启并更新」，AnyDeck 将替换并重新打开。已是最新版本时仍可手动下载 DMG。

*   **服务与诊断**　AnyDeck 每次启动后在后台检查全部 12 项服务，并在本机保存最近状态和检查时间。刷新期间可查看上次结果，点击服务名称或「检查全部」可随时复查。
    展开 ADB、HDC 或 go-ios，在安装引导右侧可手动重启对应服务。重启 ADB 或 HDC 会短暂断开该服务的设备连接。重启 iOS 服务会重新启动 AnyDeck 的设备发现并扫描 iOS 设备，保留外部隧道和投屏。
    文件互传按当前 Share Core 的发现与批次收发能力检查。局域网设备共享没有活动会话时显示「空闲」。
*   **设备连接通知**　macOS 上，Android、鸿蒙或 iOS 设备上线 2 秒后会收到桌面通知，点击可打开对应设备概览。
*   **🔌 设备发现与连接**：通过 USB 或无线方式（TCP/IP、二维码配对、配对码）自动扫描并连接 Android 设备。
    设备列表和设备墙默认显示商品名，如 Redmi K40、Galaxy Z Fold8、OPPO R15。获取不到商品名时显示型号。手动设置的别名优先，清空别名即可恢复默认名称。
*   **系统版本**　无需连接设备即可查阅 Android 18 Beta 1（API 38）、HarmonyOS SDK 26.0.1 和 iOS 27.3 的开发资料。iOS 27.4 Beta 单独标注，设备占比按来源和采样日期展示。
*   **设备录屏**　在设备墙或列表打开在线 Android、HarmonyOS 设备的「更多操作」，点「录屏」。菜单显示红色计时，设备名称旁显示「录屏中」。再点计时项即可停止，MP4 会自动保存到「设置 → 存储与缓存 → 文件保存」指定的位置。未设置时优先保存到下载目录。
    各入口录屏保存后，窗口顶部会显示完整路径。点击「打开文件」可播放视频，点击「打开文件夹」可进入所在目录。批量录屏为每个已保存的视频分别显示提示。
*   **💻 原生屏幕投影与低延迟控制**：内置纯 Rust 高性能底座，结合 Apple VideoToolbox 硬解、AudioQueue 音频直通与极低延迟触控/键盘逆向控制。
*   **DLNA 播放控制**　在 macOS 的「投屏接收」中开启 DLNA。手机投放视频后，点击播放窗口右上角的按钮，或在窗口聚焦时按空格键暂停或继续，按 `M` 静音或恢复原音量。静音只影响投放的视频。直播能否从暂停位置继续取决于片源。
*   **折叠屏投屏**　已支持 OPPO Find N5（ColorOS 16.0.10）内外屏切换。点击整机投屏工具栏的屏幕图标切换，长按恢复自动。
*   **⚙️ 快捷控制中心**：支持文本快速键入、模拟物理按键（Home、Back、Power 等）、Wi-Fi 开关、显示屏旋转及开发者选项快捷切换。
*   **手机摄像头预览与拍照**　在 macOS 的「设备 → 控制 → 摄像头」可预览 Android 12 及以上设备的前置或后置镜头。前置画面逆时针旋转 90°，后置画面顺时针旋转 90°，两者都按原比例居中显示。点击「拍照」可按预览方向和视频帧分辨率保存 JPEG 到「设置 → 存储与缓存 → 文件保存」指定的目录。前后双摄可并排预览，点击「前置拍照」或「后置拍照」保存对应镜头的画面。
*   **📦 完备的应用管理**：拖拽即可安装 APK，支持应用列表拼音检索、一键清除缓存、冻结/解冻应用、卸载及 APK 备份导出。本地 APK 和设备应用详情均显示版本名与版本码（如 `v6.2.0（91）`）、最低支持系统版本和目标系统版本。
*   **🔍 布局分析 (Layout Inspector)**：支持一键获取当前界面布局 XML 树与截图预览，辅助定位界面元素。
*   **📂 简易文件管理**：浏览 `/sdcard/` 目录，支持拖拽文件直接上传、批量下载及快速删除。
*   每次启动 AnyDeck 时，**文件互传**默认关闭。需要收发文件时，在「文件互传」页面打开开关。「附近」头像中央显示品牌 Logo，右下角标出电脑、平板或手机。同一台 Mac 通过华为和荣耀两种协议被发现时，只显示一个带电脑角标的 Apple 头像，可点击或拖入文件发送。首次从 Mac 通过华为分享发送文件时，在手机上选择“所有人可见（10 分钟）”并接收。之后可切回“仅分享过的设备可见”，AnyDeck 重启后仍使用同一设备身份。
*   **📄 实时 Logcat 日志**：一键启停 Logcat 日志流，提供关键字动态过滤与关键日志标记。
*   **🐚 交互式终端 (ADB Shell)**：多标签终端仿真器，支持命令历史记录、常用调试命令快速收藏与一键重置。
*   **🤖 模拟器一键启动**：自动扫描本地 Android 模拟器 (AVD) 并支持一键前台拉起和关闭。在 macOS 上，AnyDeck 也可通过独立的 HarmonyOS Command Line Tools 列出、启动和停止模拟器。支持安装在 `~/development/command-line-tools`，或将工具包的 `bin` 或 `emulator` 目录加入 AnyDeck 的 `PATH`。
    设备列表和设备墙会为鸿蒙模拟器显示「模拟器」标签，离线后仍可辨认。
*   在「设置」标题栏右侧输入关键词即可搜索所有分类，点击结果可跳转到对应设置项。
*   点击底栏的「网络详情」，可在工作区左下角查看本机 IP、Wi-Fi 和网络接口。

---

## 🛠️ 核心架构 (Architecture)

AnyDeck 采用现代化、轻量化、高内聚的分层架构：
*   **UI 表现层 (Flutter Desktop)**：采用响应式与玻璃拟态 (Glassmorphism) 的现代视觉体系，状态由 Riverpod 统一管理。
*   **原生渲染桥接 (Swift / Metal)**：通过 macOS 原生 Swift (`RustTexturePlugin.swift`) 实现 Metal 显存零拷贝纹理直通渲染。
*   **核心引擎层 (纯 Rust `device_bridge`)**：彻底剥离 C++ 及庞大的 FFmpeg 依赖。原生 VideoToolbox 硬件解码、AudioQueue 音频直通播放、ADB 多路 Socket 复用、触控协议编码、摄像头预览及双向剪贴板同步均由纯 Rust 实现（零 C++）。
*   **应用包名 (Bundle ID)**：各桌面端的唯一包名均已统一规范为 **`com.github.anydeck`**：
    *   macOS: `com.github.anydeck` (配置于 `macos/Runner/Configs/AppInfo.xcconfig`)
    *   Windows: CompanyName 为 `github` (配置于 `windows/runner/Runner.rc`)
    *   Linux: Application ID 为 `com.github.anydeck` (配置于 `linux/CMakeLists.txt`)

---

## 🚀 快速开始 (Quick Start)

### 1. 运行环境准备
Android 设备连接需要 ADB；内嵌投屏使用 AnyDeck 自带的服务端和 Rust 引擎，无需另外安装 scrcpy。仅“电脑本地录制”等外部 scrcpy 录制模式按需安装该 CLI。

#### 🍏 macOS 平台
```bash
# 安装 ADB
brew install android-platform-tools
```

####  Windows 平台
推荐使用 `Chocolatey` 或 `Scoop` 安装：
```bash
# 使用 Chocolatey
choco install adb ffmpeg
```

### 2. 编译与运行
固定 Flutter、Rust、CocoaPods 的初始化、IDE 配置、构建与验证命令见 [开发环境说明](DEVELOPMENT.md)。

---

## macOS 功能授权

在 macOS 的「设置 → 电脑扩展」中选择 Android 手机和前置或后置镜头，点击「开始取景」即可私下预览。画面横置或倒置时，点击画面下方的「左转 90°」或「右转 90°」调正。开启「提供给 Mac 应用」后，在腾讯会议等应用中选择 **AnyDeck Camera** 即可使用这个方向。共享期间也能旋转，前后镜头分别记忆方向。关闭取景或离开设置后，其他应用仍可继续使用已开启的共享。

同一页可安装或更新摄像头扩展。共享需要与扩展同团队签名的 AnyDeck。需要批准时点击「打开系统设置」。手机麦克风支持在本机采集、监听和静音，离开该页会停止监听和采集。登录项的批准入口在「设置 → 常规 → 开机自启」。

点击 Mac 右上角菜单栏的 **AnyDeck** 图标，可开启或关闭摄像头共享。开关下方显示手机和镜头，例如「SM F9710 · 后置镜头」。展开这一行可切换手机或前后镜头。共享关闭时，选好来源后再点击「开启摄像头共享」。共享期间切换后，会议会使用新来源。

## 🤝 参与贡献 (Contributing)

我们非常欢迎各种形式的贡献！无论是一起重构代码、修复 Bug，还是提交新的 Feature Request，都可以随时提交 PR。
在提交代码时，请遵守以下约定：
*   新增或重构的代码文件大小尽量控制在 **500 行以内**。
*   尽量将 UI 表现层与核心业务逻辑/服务控制器进行文件级分离。
*   所有的关键代码及处理逻辑请附带详尽的 **中文注释**。
*   项目引入了 [AGENTS.md](AGENTS.md) 作为 AI 编程辅助的约束规则，欢迎参考它来指导你的 AI 开发助手。

---

## 📄 开源许可证与声明 (License & Disclaimers)

*   **许可证**：本项目采用 [Apache-2.0 License](LICENSE) 开源。
*   **第三方依赖**：
    *   `assets/scrcpy/scrcpy-server.jar` 来源于开源项目 [Genymobile/scrcpy](https://github.com/Genymobile/scrcpy) 并遵循其授权协议。
    *   投屏解码与音频流基于纯 Rust (`rust/device_bridge/`) + Apple VideoToolbox 显存直通硬件解码与 AudioQueue 播放，彻底移除 C++ 插件与 FFmpeg 动态库依赖（零 C++，轻量化安全）。
*   **商标声明**：项目 `assets/brand/` 目录中所使用的各品牌 Logo（Google, Xiaomi, Huawei 等）均为各自公司的注册商标，本项目仅将其用于设备品牌识别和非商业性功能展示。
