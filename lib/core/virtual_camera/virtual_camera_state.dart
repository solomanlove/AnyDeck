/// macOS 原生虚拟摄像头快照；不携带帧数据，页面关闭后采集由原生服务管理。
class VirtualCameraState {
  const VirtualCameraState({
    this.supported = false,
    this.hostCanShare = true,
    this.installed = false,
    this.activation = 'notInstalled',
    this.managementBlocker,
    this.activationError,
    this.enabled = false,
    this.deviceId,
    this.front = false,
    this.streaming = false,
    this.clients = 0,
    this.frames = 0,
    this.error,
    this.busy = false,
  });

  factory VirtualCameraState.fromMap(Map<Object?, Object?> map) =>
      VirtualCameraState(
        supported: map['supported'] == true,
        hostCanShare: map['hostCanShare'] != false,
        installed: map['installed'] == true,
        activation: map['activation'] is String
            ? map['activation']! as String
            : 'notInstalled',
        managementBlocker: map['managementBlocker'] as String?,
        activationError: map['activationError'] as String?,
        enabled: map['enabled'] == true,
        deviceId: map['deviceId'] is String ? map['deviceId']! as String : null,
        front: map['front'] == true,
        streaming: map['streaming'] == true,
        clients: map['clients'] is num ? (map['clients']! as num).toInt() : 0,
        frames: map['frames'] is num ? (map['frames']! as num).toInt() : 0,
        error: map['error'] is String && (map['error']! as String).isNotEmpty
            ? map['error']! as String
            : null,
      );

  final bool supported;
  final bool hostCanShare;
  final bool installed;
  final String activation;
  final String? managementBlocker;
  final String? activationError;
  final bool enabled;
  final String? deviceId;
  final bool front;
  final bool streaming;
  final int clients;
  final int frames;
  final String? error;
  final bool busy;

  bool get ready =>
      supported && hostCanShare && installed && activation == 'ready';
  bool get registeredWithoutDevice => !installed && activation == 'registered';
  bool get canManage => supported && hostCanShare && managementBlocker == null;
  bool ownsDevice(String id) => enabled && deviceId == id;

  VirtualCameraState withOperation({bool busy = false, String? error}) =>
      VirtualCameraState(
        supported: supported,
        hostCanShare: hostCanShare,
        installed: installed,
        activation: activation,
        managementBlocker: managementBlocker,
        activationError: activationError,
        enabled: enabled,
        deviceId: deviceId,
        front: front,
        streaming: streaming,
        clients: clients,
        frames: frames,
        error: error,
        busy: busy,
      );

  /// 原生错误仅映射为已登记的文案，避免向用户展示内部路径和底层异常。
  String get messageKey {
    if (supported && !hostCanShare) return 'virtualCameraHostSigningRequired';
    if (error != null) {
      return switch (error) {
        'applicationsRequired' || 'virtualCameraApplicationsRequired' =>
          'virtualCameraApplicationsRequired',
        'signingRequired' ||
        'virtualCameraSigningRequired' => 'virtualCameraSigningRequired',
        'cameraUnavailable' ||
        'cameraStartFailed' => 'virtualCameraSourceFailed',
        'deviceDisconnected' ||
        'cameraDisconnected' => 'virtualCameraDisconnected',
        'virtualCameraQueueFailed' => 'virtualCameraQueueFailed',
        'virtualCameraStreamRejected' => 'virtualCameraStreamRejected',
        'virtualCameraHostSigningRequired' =>
          'virtualCameraHostSigningRequired',
        'unsupported' => 'virtualCameraUnsupported',
        'virtualCameraPreviewBlocked' => 'virtualCameraPreviewBlocked',
        'settings_open_failed' => 'virtualCameraOpenSettingsFailed',
        _ => 'virtualCameraFailed',
      };
    }
    if (!ready) return extensionMessageKey;
    if (streaming) return 'virtualCameraStreaming';
    if (enabled && clients > 0) return 'virtualCameraStarting';
    if (enabled) return 'virtualCameraWaiting';
    return 'virtualCameraReady';
  }

  /// 系统登记与视频送帧各有状态，安装操作的错误不会覆盖正在共享的画面状态。
  String get extensionMessageKey {
    if (!supported) return 'virtualCameraUnsupported';
    if (activation == 'needsApproval') return 'virtualCameraNeedsApproval';
    if (activation == 'needsReboot') return 'virtualCameraNeedsReboot';
    if (canManage && (activationError != null || activation == 'error')) {
      return switch (activationError ?? error) {
        'virtualCameraApplicationsRequired' =>
          'virtualCameraApplicationsRequired',
        'virtualCameraSigningRequired' => 'virtualCameraSigningRequired',
        _ => 'virtualCameraActivationFailed',
      };
    }
    if (registeredWithoutDevice) return 'virtualCameraWaitingForDevice';
    if (!installed) return 'virtualCameraNotInstalled';
    return 'virtualCameraReady';
  }
}
