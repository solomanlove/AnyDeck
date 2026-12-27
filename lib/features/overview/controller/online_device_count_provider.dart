import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/airplay/airplay_server_service.dart';
import '../../../core/providers/modules/device_registry_providers.dart';
import '../../airplay/airplay_mirror_target.dart';

/// 汇总设备管理中在线的设备，复用列表的 AirPlay 合并规则。
final onlineDeviceCountProvider = Provider<int>((ref) {
  final devices = ref.watch(deviceRegistryProvider);
  final airplay = ref.watch(airplaySessionProvider);
  return mergeAirPlayDevicesIntoList(devices, airplay)
      .devices
      .where((device) => device.isOnline)
      .length;
});
