import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/adb/adb_result.dart';
import '../../../core/diagnostics/service_diagnostic.dart';
import '../../../core/environment/connection_environment_service.dart';
import '../../../core/harmony/hdc_service_server.dart';
import '../../../core/ios/ios_mirror_service.dart';
import '../../../core/providers/app_providers.dart';

/// 仅三种连接工具可从诊断详情手动重启，安装引导与重启使用同一平台映射。
const diagnosticTools = {
  DiagnosticService.adb: (
    platform: TargetPlatformType.android,
    restartKey: 'restartAdb',
    busyKey: 'restartingAdb',
  ),
  DiagnosticService.hdc: (
    platform: TargetPlatformType.harmony,
    restartKey: 'restartHdc',
    busyKey: 'restartingHdc',
  ),
  DiagnosticService.ios: (
    platform: TargetPlatformType.ios,
    restartKey: 'diagnosticsRestartIos',
    busyKey: 'diagnosticsRestartingIos',
  ),
};

/// 仅响应显式重启操作。ADB 监听断开后由 Tracker 自动重连，HDC 主动更新一次。
/// iOS 重建当前窗口的设备发现，不影响其他应用持有的 go-ios 会话。
Future<AdbResult> restartDiagnosticTool(
  Ref ref,
  DiagnosticService service,
) async {
  switch (service) {
    case DiagnosticService.adb:
      return ref.read(adbServiceProvider).restartServer();
    case DiagnosticService.hdc:
      final result = await ref.read(hdcServiceProvider).restartServer();
      if (result.isSuccess &&
          ref.mounted &&
          ref.read(deviceDiscoveryTrackerProvider.exists)) {
        // 多台设备的型号查询可能较慢，服务复查无需等待整张设备表。
        unawaited(
          ref.read(deviceDiscoveryTrackerProvider).refreshHarmonyDevices(),
        );
      }
      return result;
    case DiagnosticService.ios:
      return ref
          .read(deviceDiscoveryTrackerProvider)
          .restartIosDiscovery(ref.read(iosCommandServiceProvider));
    default:
      throw ArgumentError.value(service);
  }
}
