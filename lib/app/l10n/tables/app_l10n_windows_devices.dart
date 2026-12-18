// Windows 设备只展示本平台实际可用的共享方式和驱动状态。
const windowsDeviceLabels = {
  'zh': {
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
