import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../harmony/hdc_service.dart';
import '../../providers/modules/device_tracking_providers.dart';
import '../../providers/modules/service_providers.dart';
import 'harmony_emulator_identity.dart';

final _localHdcAddress = RegExp(r'^(?:127\.0\.0\.1|\[::1\]):\d+$');

/// 设备管理与侧栏共用现代 DevEco 的探测结果。null 表示尚未确认。
final harmonyEmulatorProbesProvider = Provider.autoDispose<Map<String, bool?>>((
  ref,
) {
  final devices = ref.watch(discoveredDevicesProvider).value ?? [];
  final probes = <String, bool?>{};
  for (final device in devices) {
    if (!device.isHarmony || !device.isOnline) continue;
    if (_localHdcAddress.hasMatch(device.id) ||
        HarmonyEmulatorIdentity.matchesModel(device.model)) {
      probes[device.id] = ref.watch(_devEcoTargetProvider(device.id)).value;
    } else if (!HdcServiceDeviceInfo.isGenericOrInvalidModel(device.model)) {
      // 原网络端点被有明确型号的普通设备复用时，清除它的旧标记。
      probes[device.id] = false;
    }
  }
  return probes;
});

/// 同一个连续连接只查询一次；回环地址本身也可能是转发的真机。
final _devEcoTargetProvider = FutureProvider.autoDispose.family<bool?, String>((
  ref,
  id,
) async {
  final result = await ref.watch(hdcServiceProvider).run([
    '-t',
    id,
    'shell',
    HarmonyEmulatorIdentity.probeCommand,
  ], timeout: const Duration(seconds: 3));
  if (result.isSuccess) {
    return HarmonyEmulatorIdentity.matchesParameters(result.stdout);
  }
  // grep 未匹配时可能返回 1；HDC 通信错误由服务转入 stderr。
  if (result.exitCode == 1 &&
      result.stdout.trim().isEmpty &&
      result.stderr.trim().isEmpty) {
    return false;
  }
  return null;
});
