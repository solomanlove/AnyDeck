import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/settings/app_settings_controller.dart';
import '../adb/discovered_device.dart';
import '../../app/window/adb_snapshot_bridge.dart';
import '../providers/app_providers.dart';

/// 可替换的主窗口事件订阅入口，独立窗口不再启动 ADB 进程。
final mirrorSnapshotSourceProvider = Provider((ref) => AdbSnapshotBridge.watch);

/// 同一窗口内的投屏会话复用一个订阅，最后一个消费者释放时退订。
final mirrorTransportDevicesProvider =
    StreamProvider.autoDispose<List<DiscoveredDevice>>((ref) {
      final id = ref.watch(windowIdProvider);
      if (id.isNotEmpty) return ref.watch(mirrorSnapshotSourceProvider)(id);
      final tracker = ref.watch(deviceDiscoveryTrackerProvider);
      return Stream<List<DiscoveredDevice>>.multi((controller) {
        final subscription = tracker.deviceStream.listen(
          controller.add,
          onError: controller.addError,
          onDone: controller.close,
        );
        controller.add(tracker.currentDevices);
        controller.onCancel = subscription.cancel;
      });
    });
