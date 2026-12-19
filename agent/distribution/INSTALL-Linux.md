# AnyDeck Linux x64 安装说明

当前目标系统为 Ubuntu 24.04 x86_64，其他发行版和 ARM64 尚未验证。建议使用 DEB 自动安装系统依赖。Android 设备管理需要 ADB、手机 USB 调试授权及本机 USB 访问权限。

## DEB 安装

```bash
sudo apt update
sudo apt install ./AnyDeck-linux-x64.deb adb
anydeck
```

也可从应用菜单启动 AnyDeck。卸载请执行 `sudo apt remove anydeck`，此操作保留个人设置。

## AppImage 和便携版

两种格式均需系统提供 GTK、libmpv、FFmpeg 与 ALSA 等运行库。首次使用可执行以下命令。

```bash
sudo apt install libgtk-3-0t64 libayatana-appindicator3-1 libsqlite3-0 libstdc++6 libgl1 libegl1 libegl-mesa0 libgles2 libepoxy0 libmpv2 libavcodec60 libavutil58 libswscale7 libasound2t64 libasound2-plugins adb
chmod +x AnyDeck-linux-x64.AppImage
./AnyDeck-linux-x64.AppImage
```

无 FUSE 环境可用 `./AnyDeck-linux-x64.AppImage --appimage-extract-and-run`。选择 tar.gz 时请完整解压，保留 lib 和 data 目录。

```bash
tar -xzf AnyDeck-linux-x64.tar.gz
./bundle/any_deck
```

## 连接与限制

用 `adb devices -l` 确认序列号状态为 `device` 后打开设备管理。如果已有 Android SDK，可以在设置中指定 ADB 路径。Android 投屏使用 H.264 软件解码，设备音频需要 Android 11 或更高版本与可用的 ALSA 输出。macOS 专属的 AirPlay、虚拟设备和私有互传组件未包含在 Linux 版本中。
