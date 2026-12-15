import '../../../core/environment/connection_environment_service.dart';
import '../../../core/providers/modules/registered_device_model.dart';

/// 自动引导仅在主窗口出现，成功提示只绑定第一台上线的真实注册设备。
class QuickStartState {
  const QuickStartState({this.pending = false, this.connectedId});

  final bool pending;
  final String? connectedId;

  /// 搜索、分组、离线筛选由设备面板处理，不把筛选结果当成新用户。
  static RegisteredDevice? waitingDevice(List<RegisteredDevice> devices) {
    final candidates = devices.where((d) => !d.isShared && !d.isEmulator);
    return candidates.where((d) => d.status == 'unauthorized').firstOrNull ??
        candidates.where((d) => d.status == 'offline').firstOrNull;
  }

  static TargetPlatformType platformOf(RegisteredDevice? device) {
    if (device?.isIos == true) return TargetPlatformType.ios;
    if (device?.isHarmony == true) return TargetPlatformType.harmony;
    return TargetPlatformType.android;
  }
}
