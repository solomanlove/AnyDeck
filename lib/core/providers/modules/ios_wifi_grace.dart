import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../adb/discovered_device.dart';
import '../../ios/ios_connection_type.dart';

/// 注册表随发现流重建，独立持有计时器，避免每次刷新都重新计时。
final iosWifiGraceProvider = Provider.autoDispose<IosWifiGrace>((ref) {
  final grace = IosWifiGrace();
  ref.onDispose(grace.dispose);
  return grace;
});

/// 仅为上次通过纯 Wi-Fi 在线的 iOS 设备保留短暂的展示快照。
class IosWifiGrace {
  final _phones = <String, DiscoveredDevice>{};
  final _timers = <String, Timer>{};

  /// 只消费真实扫描结果。USB、双通道和明确的非在线状态立即覆盖旧快照。
  void observe(List<DiscoveredDevice> devices, void Function() onExpired) {
    final present = <String>{};
    for (final device in devices) {
      final id = device.id;
      present.add(id);
      _timers.remove(id)?.cancel();
      if (device.isIos &&
          device.isOnline &&
          device.iosConnectionTypes.length == 1 &&
          device.iosConnectionTypes.contains(IosConnectionType.network)) {
        _phones[id] = device;
      } else {
        _phones.remove(id);
      }
    }
    for (final id in _phones.keys) {
      if (present.contains(id)) continue;
      _timers.putIfAbsent(
        id,
        () => Timer(const Duration(seconds: 30), () {
          _timers.remove(id);
          _phones.remove(id);
          onExpired();
        }),
      );
    }
  }

  /// 已被用户移除的设备不能因宽限期重新出现在历史中。
  Iterable<DiscoveredDevice> pending(List<String> history) sync* {
    for (final id in _timers.keys) {
      if (history.contains(id)) yield _phones[id]!;
    }
  }

  void dispose() {
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    _phones.clear();
  }
}
