/// 电脑扩展的设备选择、手机麦克风与系统摄像头文案。
const virtualCameraZh = {
  'settingsDesktopExtensions': '电脑扩展',
  'desktopConnectAndroid': '请连接一台 Android 设备',
  'desktopSourceDevice': '来源设备',
  'desktopMicMonitor': '本机监听',
  'desktopCompatibility': '兼容性说明',
  'desktopSharedCamera': '正在共享的摄像头来自 {device}。',
  'desktopPhoneMicrophone': '手机麦克风',
  'desktopMicrophoneLifetime': '在这台 Mac 上监听手机声音。切换设备或离开此页会停止采集。',
  'virtualCameraTitle': '手机摄像头扩展',
  'virtualCameraLens': '使用镜头',
  'virtualCameraExtension': '系统扩展',
  'virtualCameraSdk': '共享手机镜头需要 Android 12（API 31）或以上。',
  'virtualCameraIntro':
      '开启后，在腾讯会议、Zoom 或 FaceTime 的视频设置中选择 AnyDeck Camera。',
  'virtualCameraInstall': '安装摄像头扩展',
  'virtualCameraUpdate': '更新摄像头扩展',
  'virtualCameraUninstall': '卸载摄像头扩展',
  'virtualCameraEnable': '提供给 Mac 应用',
  'virtualCameraStop': '停止提供摄像头',
  'virtualCameraLifetime': '取景或视频应用使用时启动镜头。离开设置后继续共享，可在菜单栏开启或关闭共享、切换手机和镜头。',
  'trayCameraStart': '开启摄像头共享',
  'trayCameraStop': '关闭摄像头共享',
  'trayCameraChoose': '选择手机和镜头',
  'virtualCameraPreviewTitle': '画面预览',
  'virtualCameraPreviewOpen': '开始取景',
  'virtualCameraPreviewClose': '关闭取景',
  'virtualCameraPreviewPrivate': '仅在 AnyDeck 内取景。开启共享后，会议会沿用这里调好的方向。',
  'virtualCameraPreviewShared': '显示 AnyDeck Camera 提供给 Mac 应用的画面。',
  'virtualCameraRotateLeft': '左转 90°',
  'virtualCameraRotateRight': '右转 90°',
  'virtualCameraRotationFailed': '未能旋转画面，请重新打开取景后再试。',
  'virtualCameraPreviewUnavailable': '无法读取预览画面，请关闭取景后重试。',
  'virtualCameraPreviewShareRequired': '该设备的系统摄像头共享已关闭。',
  'virtualCameraUnsupported': '系统摄像头需要 macOS 13 或以上。',
  'virtualCameraNotInstalled': '请先安装摄像头扩展，并按系统提示批准。',
  'virtualCameraNeedsApproval': '请在系统设置中批准 AnyDeck 摄像头扩展。',
  'virtualCameraOpenSettings': '打开系统设置',
  'virtualCameraOpenSettingsFailed': '无法打开系统设置，请从 Apple 菜单手动进入后批准摄像头扩展。',
  'virtualCameraNeedsReboot': '系统要求重启 Mac 后启用摄像头扩展。',
  'virtualCameraWaitingForDevice': 'macOS 已登记扩展，正在等待摄像头出现。若长时间没有出现，可在此卸载扩展后重新安装。',
  'virtualCameraReady': '摄像头扩展已就绪。',
  'virtualCameraWaiting': '已启用，等待视频应用选择 AnyDeck Camera。',
  'virtualCameraStarting': '正在连接手机镜头…',
  'virtualCameraStreaming': '正在向 Mac 视频应用提供手机画面。',
  'virtualCameraApplicationsRequired': '请将 AnyDeck 放到“应用程序”文件夹后安装扩展。',
  'virtualCameraSigningRequired': '当前构建缺少摄像头扩展所需签名，请使用已签名版本。',
  'virtualCameraActivationFailed': '系统未能完成扩展操作，请重试并查看 macOS 的批准提示。',
  'virtualCameraSourceFailed': '手机镜头启动失败，请检查连接、摄像头占用和手机权限。',
  'virtualCameraDisconnected': '手机已断开，请重新连接后开启。',
  'virtualCameraQueueFailed': '无法将画面发送到 AnyDeck Camera。请关闭「提供给 Mac 应用」后重新开启。',
  'virtualCameraStreamRejected': '摄像头扩展拒绝接收画面。请使用与扩展同团队签名的 AnyDeck，更新摄像头扩展后重新开启共享。',
  'virtualCameraHostSigningRequired': '当前 AnyDeck 缺少开发团队签名。请打开「应用程序」中与扩展同团队签名的 AnyDeck，再开启共享。',
  'virtualCameraFailed': '系统摄像头暂不可用，请检查扩展批准状态后重试。',
  'virtualCameraPreviewPaused': '此手机正在共享镜头。要恢复本地预览，请在「设置 → 电脑扩展」中停止共享。',
  'virtualCameraPreviewBlocked': '此手机镜头正由其他窗口使用，请停止已有预览或摄像头共享后重试。',
};

const virtualCameraEn = {
  'settingsDesktopExtensions': 'Computer extensions',
  'desktopConnectAndroid': 'Connect an Android device',
  'desktopSourceDevice': 'Source device',
  'desktopMicMonitor': 'Listen on this Mac',
  'desktopCompatibility': 'Compatibility',
  'desktopSharedCamera': 'Currently sharing the camera from {device}.',
  'desktopPhoneMicrophone': 'Phone microphone',
  'desktopMicrophoneLifetime': 'Listen to the phone on this Mac. Switching devices or leaving this page stops capture.',
  'virtualCameraTitle': 'Phone camera extension',
  'virtualCameraLens': 'Camera lens',
  'virtualCameraExtension': 'System extension',
  'virtualCameraSdk': 'Sharing a phone camera requires Android 12 (API 31) or later.',
  'virtualCameraIntro':
      'Turn on sharing, then choose AnyDeck Camera in the video settings of Tencent Meeting, Zoom or FaceTime.',
  'virtualCameraInstall': 'Install camera extension',
  'virtualCameraUpdate': 'Update camera extension',
  'virtualCameraUninstall': 'Uninstall camera extension',
  'virtualCameraEnable': 'Share with Mac apps',
  'virtualCameraStop': 'Stop camera sharing',
  'virtualCameraLifetime':
      'Previewing here or using a video app starts the camera. Sharing continues after leaving Settings. Use the menu bar to start or stop sharing and switch phones or lenses.',
  'trayCameraStart': 'Start camera sharing',
  'trayCameraStop': 'Stop camera sharing',
  'trayCameraChoose': 'Choose phone and lens',
  'virtualCameraPreviewTitle': 'Camera preview',
  'virtualCameraPreviewOpen': 'Start preview',
  'virtualCameraPreviewClose': 'Close preview',
  'virtualCameraPreviewPrivate': 'Preview privately in AnyDeck. Meetings use this orientation when you start sharing.',
  'virtualCameraPreviewShared': 'Shows the video AnyDeck Camera supplies to Mac apps.',
  'virtualCameraRotateLeft': 'Rotate left 90°',
  'virtualCameraRotateRight': 'Rotate right 90°',
  'virtualCameraRotationFailed': 'Could not rotate the video. Reopen the preview and try again.',
  'virtualCameraPreviewUnavailable': 'Could not read the preview. Close it and try again.',
  'virtualCameraPreviewShareRequired': 'System camera sharing for this device is off.',
  'virtualCameraUnsupported': 'The system camera requires macOS 13 or later.',
  'virtualCameraNotInstalled':
      'Install the camera extension, then approve it in System Settings.',
  'virtualCameraNeedsApproval':
      'Approve the AnyDeck camera extension in System Settings.',
  'virtualCameraOpenSettings': 'Open System Settings',
  'virtualCameraOpenSettingsFailed':
      'Could not open System Settings. Open it from the Apple menu to approve the camera extension.',
  'virtualCameraNeedsReboot':
      'macOS requires a restart to enable the camera extension.',
  'virtualCameraWaitingForDevice':
      'macOS registered the extension. Waiting for the camera to appear. If it stays unavailable, uninstall and reinstall the extension here.',
  'virtualCameraReady': 'Camera extension is ready.',
  'virtualCameraWaiting':
      'Enabled. Waiting for a video app to select AnyDeck Camera.',
  'virtualCameraStarting': 'Connecting to the phone camera…',
  'virtualCameraStreaming': 'Sending phone video to Mac apps.',
  'virtualCameraApplicationsRequired':
      'Move AnyDeck to Applications before installing the extension.',
  'virtualCameraSigningRequired':
      'This build lacks the required camera extension signature. Use a signed build.',
  'virtualCameraActivationFailed':
      'macOS could not complete the extension request. Try again and check for an approval prompt.',
  'virtualCameraSourceFailed':
      'Could not start the phone camera. Check the connection, camera use and phone permissions.',
  'virtualCameraDisconnected':
      'Phone disconnected. Reconnect and enable sharing again.',
  'virtualCameraQueueFailed':
      'Could not send video to AnyDeck Camera. Turn “Share with Mac apps” off and back on.',
  'virtualCameraFailed':
      'System camera unavailable. Check extension approval and try again.',
  'virtualCameraStreamRejected':
      'The camera extension declined the video stream. Use an AnyDeck build signed by the same team, update the camera extension, then turn sharing on again.',
  'virtualCameraHostSigningRequired':
      'This AnyDeck build has no developer team signature. Open the copy in Applications signed by the camera extension’s team, then turn on sharing.',
  'virtualCameraPreviewPaused':
      'This phone is sharing its camera. Stop sharing in Settings → Computer extensions to resume the local preview.',
  'virtualCameraPreviewBlocked':
      'This phone camera is in use by another window. Stop the current preview or camera sharing and try again.',
};
