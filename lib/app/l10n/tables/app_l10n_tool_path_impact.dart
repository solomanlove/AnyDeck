/// 核心依赖标题旁的悬停说明，按工具名介绍实际用途。
const toolPathImpactZh = {
  'toolPathImpact-adb':
      'ADB 用于发现和无线配对 Android 设备、启动投屏、执行 Shell 命令、安装 APK、传输文件和查看 Logcat 日志。',
  'toolPathImpact-hdc':
      'HDC 用于发现和连接 HarmonyOS 调试设备、执行 Shell 命令、安装 HAP、传输文件和查看 HiLog 日志。',
  'toolPathImpact-ios':
      'go-ios 用于发现 iOS 真机、安装和卸载应用、传输应用文件、查看进程和系统日志，以及启用 WebDriverAgent（WDA）控制。',
  'toolPathImpact-scrcpy':
      'scrcpy 用于在外部窗口投屏 Android 设备。macOS 上的内置投屏使用 AnyDeck 自带的组件。',
  'toolPathImpact-emulator':
      'Android Emulator 用于列出、启动或冷启动本机的 Android 虚拟设备（AVD）。',
  'toolPathImpact-avdmanager':
      'avdmanager 通过 Android SDK 删除虚拟设备（AVD）。工具缺失时，AnyDeck 会尝试直接删除该设备的本地文件。',
  'toolPathImpact-iproxy':
      'iproxy 通过 USB 连接 WebDriverAgent（WDA），让你在 iOS 投屏窗口中点击、滑动和输入文字。',
};

const toolPathImpactEn = {
  'toolPathImpact-adb': 'ADB discovers and wirelessly pairs Android devices, starts screen mirroring, runs shell commands, installs APKs, transfers files, and streams Logcat logs.',
  'toolPathImpact-hdc': 'HDC discovers and connects to HarmonyOS devices for debugging, runs shell commands, installs HAP packages, transfers files, and streams HiLog messages.',
  'toolPathImpact-ios': 'go-ios discovers physical iOS devices, installs and removes apps, transfers app files, shows processes and system logs, and enables WebDriverAgent (WDA) control.',
  'toolPathImpact-scrcpy': 'scrcpy mirrors Android devices in an external window. On macOS, AnyDeck uses its own components for built-in mirroring.',
  'toolPathImpact-emulator': 'Android Emulator lists local Android virtual devices (AVDs) and lets you start them or perform a cold boot.',
  'toolPathImpact-avdmanager': 'avdmanager deletes virtual devices through the Android SDK. If unavailable, AnyDeck tries to delete the local files for that device directly.',
  'toolPathImpact-iproxy': 'iproxy connects to WebDriverAgent (WDA) over USB to enable taps, swipes, and text input in the iOS mirror window.',
};
