// Windows 设备只展示本平台实际可用的共享方式和驱动状态。
const windowsDeviceLabels = {
  'zh': {
    'shareBluetoothPairHint': '请在 Windows 中配对手机，再点击刷新。接收设备需要支持蓝牙 Object Push。',
    'shareBluetoothConfirm': '将通过蓝牙发送至所选设备。请在接收设备上确认。',
    'shareBluetoothHandedOff': '对方已确认接收蓝牙文件。',
    'shareBluetoothUnavailable': '蓝牙传输不可用或被拒绝，请确认设备已配对并支持 Object Push。',
    'iosUsbMacOnly': '未找到 Windows USB 采集组件，请检查 AnyDeck 安装目录。',
    'iosUsbDeviceMissing':
        '未找到可用的 iPhone QuickTime 接口。需要匹配的 WinUSB 绑定，本版本未安装驱动。',
    'iosUsbRecord': '录制 USB 投屏（.mp4）',
    'iosAirplayRecord': '录制 AirPlay 投屏（.mp4）',
    'desktopMicrophoneLifetime': '在这台电脑上监听手机声音。切换设备或离开此页会停止监听。',
    'virtualCameraEnable': '提供给 Windows 应用',
    'virtualCameraIntro': '在支持 DirectShow 的 64 位视频应用中选择 AnyDeck Camera。',
    'virtualCameraLifetime': '开启后立即采集，离开设置后继续共享。请在此关闭共享。',
    'virtualCameraPreviewShared': '显示 AnyDeck Camera 提供给 Windows 应用的画面。',
    'virtualCameraStreaming': '正在向 Windows 视频应用提供手机画面。',
    'virtualCameraNotInstalled':
        '未检测到已注册的 AnyDeck Camera。当前版本未安装此 DirectShow 扩展。',
    'virtualCameraExtension': 'DirectShow 扩展',
    'virtualCameraUnsupported': '正在检查 Windows 摄像头扩展。',
  },
  'en': {
    'shareBluetoothPairHint': 'Pair the phone in Windows and refresh. The receiver must support Bluetooth Object Push.',
    'shareBluetoothConfirm': 'Send this file to the selected Bluetooth device and accept it on the receiver.',
    'shareBluetoothHandedOff':
        'The receiver acknowledged the Bluetooth transfer.',
    'shareBluetoothUnavailable': 'Transfer unavailable or declined. Check pairing and Object Push support.',
    'iosUsbMacOnly': 'Windows USB capture components are missing from the AnyDeck installation.',
    'iosUsbDeviceMissing': 'No iPhone QuickTime interface is available. This build does not install the required WinUSB binding.',
    'iosUsbRecord': 'Record USB mirroring (.mp4)',
    'iosAirplayRecord': 'Record AirPlay mirroring (.mp4)',
    'desktopMicMonitor': 'Listen on this PC',
    'desktopMicrophoneLifetime': 'Listen on this PC. Switching devices or leaving this page stops monitoring.',
    'virtualCameraEnable': 'Share with Windows apps',
    'virtualCameraIntro':
        'Select AnyDeck Camera in a 64-bit DirectShow video app.',
    'virtualCameraLifetime': 'Capture starts immediately and continues when you leave settings. Stop sharing here.',
    'virtualCameraPreviewShared':
        'Shows the AnyDeck Camera feed shared with Windows apps.',
    'virtualCameraStreaming': 'Streaming to a Windows video app.',
    'virtualCameraNotInstalled': 'AnyDeck Camera is not registered. This build does not install the DirectShow extension.',
    'virtualCameraExtension': 'DirectShow extension',
    'virtualCameraUnsupported': 'Checking the Windows camera extension.',
  },
};
