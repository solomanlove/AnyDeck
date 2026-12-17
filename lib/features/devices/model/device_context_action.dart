import '../../../core/providers/modules/registered_device_model.dart';
import '../../../core/providers/modules/adb_reconnect_provider.dart';

/// 设备右键菜单动作与平台能力；不创建连接或执行设备命令。
enum DeviceContextAction {
  screenshot('screenshot'),
  record('screenRecord'),
  preview('deviceWorkspacePreview'),
  mirror('screenMirror'),
  airplayGuide('iosAirplayAction'),
  overview('deviceInfo', toolSlug: 'overview'),
  apps('apps', toolSlug: 'apps'),
  files('files', toolSlug: 'files'),
  terminal('terminal', toolSlug: 'terminal'),
  edit('editDeviceInfo'),
  share('deviceShare'),
  wireless('wirelessConnect'),
  reconnect('adbAutoReconnect'),
  leaveShare('deviceShareLeave'),
  disconnect('disconnect');

  const DeviceContextAction(this.labelKey, {this.toolSlug});

  final String labelKey;
  final String? toolSlug;

  /// Wi-Fi 发现仅支持设备管理。已匹配的镜像会话和 USB 通道仍可直接开窗。
  static DeviceContextAction mirrorFor(
    RegisteredDevice device, {
    required bool hasAirPlaySession,
  }) {
    final wifiOnly = device.hasIosNetworkConnection && !device.hasUsbConnection;
    return device.isOnline && wifiOnly && !hasAirPlaySession
        ? airplayGuide
        : mirror;
  }

  /// 纯 AirPlay 行没有 go-ios UDID，只提供已有投屏窗口入口。
  bool isVisibleFor(RegisteredDevice device, {bool hasAirPlaySession = false}) {
    if (device.id.startsWith('airplay-')) return this == mirror;
    if (this == mirror || this == airplayGuide) {
      return this == mirrorFor(device, hasAirPlaySession: hasAirPlaySession);
    }
    if (this == record) return !device.isIos;
    if (this == share || this == wireless) {
      return !device.isIos &&
          (!device.isHarmony || this == share && !device.isHarmonyEmulator) &&
          !device.isShared &&
          !device.id.startsWith('emulator-');
    }
    if (this == reconnect) return reconnectIdentity(device) != null;
    if (this == leaveShare || this == disconnect) {
      if (device.isHarmony && device.isShared) {
        return this == leaveShare && device.isOnline;
      }
      if (this == leaveShare) return false;
      return device.isOnline &&
          !device.isIos &&
          device.connections.any((id) => id.contains(':') || id.contains('.'));
    }
    return this != terminal || !device.isIos;
  }

  /// iOS 的 AirPlay LIVE 不代表 go-ios 在线，设备命令必须有真实连接。
  bool isEnabledFor(RegisteredDevice device, {bool hasAirPlaySession = false}) {
    if (!isVisibleFor(device, hasAirPlaySession: hasAirPlaySession)) return false;
    final connected =
        device.isOnline &&
        (!device.isIos || device.iosConnectionTypes.isNotEmpty);
    return switch (this) {
      overview || edit || wireless || reconnect => true,
      mirror =>
        hasAirPlaySession ||
            (connected && (!device.isIos || device.hasUsbConnection)),
      _ => connected,
    };
  }
}
