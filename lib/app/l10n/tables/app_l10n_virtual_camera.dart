/// AnyDeck 系统摄像头安装、采集与会议使用状态。
const virtualCameraZh = {
  'virtualCameraTitle': '手机摄像头扩展',
  'virtualCameraIntro':
      '在腾讯会议、Zoom 或 FaceTime 中选择 AnyDeck Camera。会议声音使用该应用选择的麦克风。',
  'virtualCameraInstall': '安装摄像头扩展',
  'virtualCameraUpdate': '更新摄像头扩展',
  'virtualCameraUninstall': '卸载摄像头扩展',
  'virtualCameraEnable': '提供给 Mac 应用',
  'virtualCameraStop': '停止提供摄像头',
  'virtualCameraLifetime': '视频应用使用时才启动手机镜头。离开设置后继续共享，可在菜单栏停止。',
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
  'virtualCameraSourceFailed': '手机镜头启动失败，请检查连接、摄像头占用和手机权限。',
  'virtualCameraDisconnected': '手机已断开，请重新连接后开启。',
  'virtualCameraQueueFailed': '无法将画面发送到 AnyDeck Camera。请关闭「提供给 Mac 应用」后重新开启。',
  'virtualCameraStreamRejected': '摄像头扩展拒绝接收画面。请使用与扩展同团队签名的 AnyDeck，更新摄像头扩展后重新开启共享。',
  'virtualCameraHostSigningRequired': '当前 AnyDeck 缺少开发团队签名。请打开与摄像头扩展同团队签名的版本来共享手机画面。',
  'virtualCameraFailed': '系统摄像头暂不可用，请检查扩展批准状态后重试。',
  'virtualCameraPreviewPaused': '此手机正在共享镜头。要恢复本地预览，请在「设置 → 电脑扩展」中停止共享。',
  'virtualCameraPreviewBlocked': '此手机镜头正由其他窗口使用，请停止已有预览或摄像头共享后重试。',
};

const virtualCameraEn = {
  'virtualCameraTitle': 'Phone camera extension',
  'virtualCameraIntro':
      'Choose AnyDeck Camera in Tencent Meeting, Zoom or FaceTime. Meeting audio uses the microphone selected in that app.',
  'virtualCameraInstall': 'Install camera extension',
  'virtualCameraUpdate': 'Update camera extension',
  'virtualCameraUninstall': 'Uninstall camera extension',
  'virtualCameraEnable': 'Share with Mac apps',
  'virtualCameraStop': 'Stop camera sharing',
  'virtualCameraLifetime':
      'The phone camera starts when a video app uses it. Sharing continues after you leave Settings. You can stop it from the menu bar.',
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
      'This AnyDeck build has no developer team signature. Open a build signed by the same team as the camera extension to share video.',
  'virtualCameraPreviewPaused':
      'This phone is sharing its camera. Stop sharing in Settings → Computer extensions to resume the local preview.',
  'virtualCameraPreviewBlocked':
      'This phone camera is in use by another window. Stop the current preview or camera sharing and try again.',
};
