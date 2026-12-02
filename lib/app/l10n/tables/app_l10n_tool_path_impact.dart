/// 核心依赖卡片底部的功能说明，按配置工具名与实际调用范围对应。
const toolPathImpactZh = {
  'toolPathImpact-adb': '缺少 ADB 时，无法发现或无线配对 Android 设备，也无法启动投屏、执行 Shell 命令、安装 APK、传输文件或查看 Logcat 日志。',
  'toolPathImpact-hdc':
      '缺少 HDC 时，无法发现或连接 HarmonyOS 调试设备，也无法执行 Shell 命令、安装 HAP、传输文件或查看 HiLog 日志。',
  'toolPathImpact-ios': '缺少 go-ios 时，无法发现 iOS 真机、安装或卸载应用、传输应用文件、查看进程和系统日志，或启用 WebDriverAgent（WDA）控制。',
  'toolPathImpact-scrcpy':
      '缺少 scrcpy 时，无法通过外部 scrcpy 窗口投屏。macOS 上的内置投屏使用 AnyDeck 自带的组件。',
  'toolPathImpact-emulator':
      '缺少 Android Emulator 时，「模拟器管理」无法列出本机 Android 虚拟设备（AVD），也无法启动或冷启动这些设备。',
  'toolPathImpact-avdmanager': '缺少 avdmanager 时，无法通过 Android SDK 删除虚拟设备（AVD）。AnyDeck 会尝试直接删除该 AVD 的本地文件。',
  'toolPathImpact-iproxy':
      '缺少 iproxy 时，无法通过 USB 连接 WebDriverAgent（WDA），也无法在 iOS 投屏窗口中点击、滑动或输入文字。',
};

const toolPathImpactEn = {
  'toolPathImpact-adb': 'Without ADB, AnyDeck cannot discover or wirelessly pair Android devices, start screen mirroring, run shell commands, install APKs, transfer files, or stream Logcat logs.',
  'toolPathImpact-hdc': 'Without HDC, AnyDeck cannot discover or connect to HarmonyOS devices for debugging, run shell commands, install HAP packages, transfer files, or stream HiLog messages.',
  'toolPathImpact-ios': 'Without go-ios, AnyDeck cannot discover physical iOS devices, install or remove apps, transfer app files, view processes or system logs, or start WebDriverAgent (WDA) control.',
  'toolPathImpact-scrcpy': 'Without scrcpy, you cannot mirror an Android screen in an external scrcpy window. On macOS, AnyDeck uses its own components for built-in mirroring.',
  'toolPathImpact-emulator': 'Without Android Emulator, the Emulators page cannot list, launch, or cold boot local Android virtual devices (AVDs).',
  'toolPathImpact-avdmanager': 'Without avdmanager, AnyDeck cannot use the Android SDK to delete an AVD. It tries to delete the local files for that virtual device directly.',
  'toolPathImpact-iproxy': 'Without iproxy, AnyDeck cannot connect to WebDriverAgent (WDA) over USB. Taps, swipes, and text input in the iOS mirror window are unavailable.',
};
