import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/device_info/device_info_service.dart';
import '../../../core/providers/app_providers.dart';
import '../model/device_list_presentation.dart';

/// 列表、设备墙、排序与搜索共用名称。仅在页面实际订阅时补齐缺失的商品名。
final deviceListNameProvider = Provider.autoDispose
    .family<String, RegisteredDevice>((ref, device) {
      final alias = DeviceListPresentation.alias(device);
      if (alias != null) return alias;
      final cached = ref.watch(
        cachedDeviceIdentity(device).select((identity) => identity.name),
      );
      final name = DeviceListPresentation.defaultName(device, cached);
      if (device.isOnline &&
          !device.isIos &&
          !device.isHarmony &&
          !device.isShared &&
          !device.isEmulator &&
          (name == device.defaultDisplayName ||
              DeviceListPresentation.matchesModel(device, name))) {
        // TLS 首帧可能尚未载入注册表，沿用注册表的 mDNS 序列号解析规则。
        final serial = DeviceRegistryStorage.getFallbackSerial(
          device.serial ?? device.id,
        );
        ref.watch(deviceListNameProbeProvider((device.id, serial)));
      }
      return name;
    });

/// 用稳定的通道和物理身份合并重复请求，切换视图、筛选和刷新标签不重复启动 ADB。
final deviceListNameProbeProvider = FutureProvider.autoDispose
    .family<void, (String, String)>((ref, key) async {
      final (id, serial) = key;
      final service = ref.watch(deviceInfoServiceProvider);
      try {
        await ref
            .read(adbWirelessConnectionProvider.notifier)
            .waitForPreparation(id);
        if (!ref.mounted) return;
        final changed = await service.fillMissingProductName(
          id,
          serial,
          isActive: () => ref.mounted,
        );
        if (changed && ref.mounted) invalidateDeviceIdentity(ref, id, serial);
      } on Exception {
        // 连接暂不可用时继续展示型号，手动刷新或设备重连时再尝试。
      }
    });
