# AnyDeck 🚀

[![License](https://img.shields.io/badge/License-Apache--2.0-blue.svg)](LICENSE)
[![Flutter](https://img.shields.io/badge/Flutter-3.50.0-blue.svg?logo=flutter)](https://flutter.dev)
[![Platform](https://img.shields.io/badge/Platform-macOS%20%7C%20Windows%20%7C%20Linux-lightgrey.svg)](#)

**English** | [简体中文](README_ZH.md)

AnyDeck is a lightweight desktop developer toolbox for Android debugging and scrcpy workflows, built with Flutter Desktop. It streamlines daily Android development and QA testing operations by integrating commonly used ADB commands and screen mirroring controls into a clean, modern graphical interface.

---

## 📷 Screenshots & Demos

| Device Overview | Device Control | Device List |
| :---: | :---: | :---: |
| ![Device Overview](docs/screenshots/home.png) | ![Device Control](docs/screenshots/control.png) | ![Device List](docs/screenshots/devices.png) |
| Screen Mirroring | Application Manager | File Manager |
| ![Screen Mirroring](docs/screenshots/mirror.png) | ![Application Manager](docs/screenshots/Apps.png) | ![File Manager](docs/screenshots/files.png) |
| Live Logcat | Performance Monitor | Process Manager |
| ![Live Logcat](docs/screenshots/logcat.png) | ![Performance Monitor](docs/screenshots/performance.png) | ![Process Manager](docs/screenshots/process.png) |

---

## ✨ Features

*   **🔌 Device Discovery & Pairing**: Automatically scan and connect via USB or wireless methods (TCP/IP, QR code scanning, and pairing code).
*   **Device screen recording** — Open an online Android or HarmonyOS device’s actions in the wall or list and select **Record Screen**. The menu shows a red timer and the device shows a **Recording** badge. Select the timer to stop. AnyDeck saves the MP4 to the directory set in **Settings → Storage & cache → File saving**, using Downloads by default.
    After each recording is saved, its full path appears at the top of the window. Choose **Open file** to play the video or **Open folder** to visit its location. Batch recordings have a separate notice for each saved file.
*   **📺 Native Screen Mirroring & Low-Latency Control**: Built-in pure Rust engine with Apple VideoToolbox hardware decoding, AudioQueue audio pass-through, and zero-latency touch/keyboard reverse control.
*   **⚙️ Quick Control Center**: Send text input, emulate hardware key events (Home, Back, Power, volume), toggle Wi-Fi, rotate screen, and inspect current window focus.
*   **Camera photos** — On macOS, open **Device → Control → Camera** for an Android 12 or newer device. Start the preview and select **Take photo** to save a JPEG at the video frame’s resolution and in the orientation shown. Dual-camera previews have a shutter for each lens. Photos go to the folder under **Settings → Storage & cache → File saving**.
*   **📦 Application Manager**: Drag-and-drop APK files to install. Support app searching (pinyin supported), clearing data, freezing/unfreezing, uninstalling, and exporting/backing up APKs.
*   **🔍 Layout Inspector**: View the XML hierarchy layout tree of the current Android screen with interactive screenshot outlines.
*   **📂 File Browser**: Explore `/sdcard/`, upload files via drag-and-drop, batch-download files, and delete them.
*   **📄 Live Logcat**: Start/stop active Logcat logging with dynamic keyword filters and high-priority flags.
*   **🐚 Interactive Terminal**: Multi-tab embedded ADB Shell emulator with shell command history and a collection of custom diagnostic bookmarks.
*   **🤖 Emulator Manager**: List, start, and monitor local Android Virtual Devices (AVD). On macOS, AnyDeck can also list, start, and stop HarmonyOS emulators using standalone Command Line Tools. Install the tools under `~/development/command-line-tools` or add their `bin` or `emulator` directory to AnyDeck’s `PATH`.
    The device list and device wall show an “Emulator” label on HarmonyOS emulators, even when they are offline.
*   Type in the upper-right corner of Settings to search across categories. Select a result to jump to that setting.
*   Select **Network details** in the status bar to see the host IP, Wi-Fi and network interface in the lower-left corner of the workspace.

---

## 🛠️ Architecture & Core Engine

AnyDeck uses a modern, lightweight, high-performance architecture:
-   **UI Layer (Flutter Desktop)**: Implements responsive grids and glassmorphism styling, state managed cleanly via Riverpod.
-   **Native Render Bridge (Swift / Metal)**: Zero-copy hardware texture sharing via native macOS Metal framework (`RustTexturePlugin.swift`).
-   **Core Engine (Pure Rust `device_bridge`)**: 100% C++ free and FFmpeg free. Native Apple VideoToolbox hardware decoding, AudioQueue audio pass-through, ADB socket multiplexing, touch/mouse control protocol, camera preview, and bidirectional clipboard sync.
-   **Package Name (Bundle ID)**: The default unique application identifier is configured as **`com.github.anydeck`** across all desktop platforms:
    *   macOS: `com.github.anydeck` (configured in `macos/Runner/Configs/AppInfo.xcconfig`)
    *   Windows: CompanyName `github` (configured in `windows/runner/Runner.rc`)
    *   Linux: Application ID `com.github.anydeck` (configured in `linux/CMakeLists.txt`)

---

## 🚀 Quick Start

### 1. Prerequisites
Android 设备连接需要 ADB；内嵌投屏和电脑本地录制均使用 AnyDeck 自带的服务端与 Rust 引擎，无需另外安装 scrcpy。电脑本地录制支持 MP4 视频与可用的设备音频。

#### 🍏 macOS
```bash
# Install ADB
brew install android-platform-tools
```

####  Windows
We recommend using `Chocolatey` or `Scoop`:
```bash
# Using Chocolatey
choco install adb ffmpeg
```

### 2. Build & Run
See [DEVELOPMENT.md](DEVELOPMENT.md) for the pinned Flutter, Rust and CocoaPods environment, setup, IDE configuration and build commands.

### macOS permission prompts

On macOS, go to **Settings → Computer extensions**, select an Android phone and its front or rear lens, then choose **Start preview** to see the picture privately. Use **Rotate left 90°** or **Rotate right 90°** below the picture to make it upright. Enable **Share with Mac apps** and select **AnyDeck Camera** in Tencent Meeting or another video app to use that orientation. You can also rotate while sharing. AnyDeck remembers the direction for each lens. Closing the preview or leaving Settings keeps sharing available to other apps.

You can install or update the camera extension on this page. Sharing requires an AnyDeck build signed by the same team as the extension. Select **Open System Settings** if macOS requests approval. The same page lets you capture, monitor and mute the phone microphone locally. Leaving the page stops microphone capture. Login item approval is under **Settings → General → Launch at startup**.

### macOS 自动发布

GitHub Actions 的 `macOS Release` 支持手动构建；推送与 App 版本一致的 `v*` Tag 后，分别构建 Apple Silicon（arm64）和 Intel（x86_64），全部通过验证后将 DMG、ZIP、SHA-256 与安装说明上传到 [Releases](https://github.com/solomanlove/AnyDeck/releases)。首次使用前需配置 Share Core 的只读 Deploy key，详见 [发布配置说明](agent/knowledge/adb-github-macos-release.md)。

此发布通道使用免费 ad-hoc 签名，未经 Apple 公证；安装方式、设备 CLI 依赖及虚拟摄像头限制见 [macOS 安装说明](agent/distribution/INSTALL-macOS.md)。

---

## 🤝 Contributing

Contributions are welcome! Please follow these standards when contributing:
*   Keep modified/new Dart files under **500 lines** for readability.
*   Separate UI presentation code from background services or state controllers.
*   Write inline comments in **Chinese** (comments inside `lib/` default to Chinese as per workspace rules).
*   Check out [AGENTS.md](AGENTS.md) to see the rules used to guide our AI coding workflows.

---

## 📄 License & Disclaimers

*   **License**: Licensed under the [Apache-2.0 License](LICENSE).
*   **Third-party Components**:
    *   `assets/scrcpy/scrcpy-server.jar` is compiled from the open-source [Genymobile/scrcpy](https://github.com/Genymobile/scrcpy) project and respects its license.
    *   Video decoding and device mirroring are powered by pure Rust (`rust/device_bridge/`) with native Apple VideoToolbox hardware acceleration, AudioQueue audio playback, and Swift Metal texture sharing (100% C++ free, FFmpeg free).
*   **Trademarks**: All brand logos (Google, Xiaomi, Huawei, etc.) in `assets/brand/` are properties of their respective trademark holders. They are used in this project solely for non-commercial device identification purposes.
