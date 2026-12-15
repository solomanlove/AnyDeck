import 'dart:io';

import 'package:any_deck/app/window/desktop_window_manager_service.dart';
import 'package:any_deck/core/adb/device_discovery_tracker.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/core/providers/modules/adb_reconnect_provider.dart';
import 'package:any_deck/features/mcp/controller/mcp_server_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/wireless_adb_fake.dart';

/// 退出测试只注册桌面生命周期，不调用窗口销毁和进程退出。
class _Tracker extends Fake implements DeviceDiscoveryTracker {
  int releases = 0;
  bool background = false;
  @override
  void dispose() => releases++;
  @override
  void setBackground(bool value) => background = value;
}

class _Registry extends DeviceRegistryNotifier {
  @override
  List<RegisteredDevice> build() => const [
    RegisteredDevice(
      id: 'PHONE',
      serial: 'PHONE',
      status: 'offline',
      isOnline: false,
    ),
  ];
}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  test('隐藏保留监听，显式退出合并清理，停止待重连任务和原生订阅', () async {
    SharedPreferences.setMockInitialValues({});
    final calls = <String>[];
    for (final name in [
      'any_deck/host_network/events',
      'mixin.one/desktop_multi_window/channels',
      'tray_manager',
    ]) {
      final channel = MethodChannel(name);
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    }
    final tracker = _Tracker();
    final adb = WirelessAdbFake();
    final c = ProviderContainer(
      overrides: [
        deviceDiscoveryTrackerProvider.overrideWithValue(tracker),
        deviceRegistryProvider.overrideWith(_Registry.new),
        adbServiceProvider.overrideWithValue(adb),
      ],
    );
    addTearDown(c.dispose);
    c.read(deviceDiscoveryTrackerProvider);
    DesktopWindowManagerService.setProviderContainer(c);
    await c.read(mcpServerProvider.notifier).initialized;
    final controller = c.read(adbReconnectProvider.notifier);
    await controller.setEnabled('PHONE', true);
    expect(controller.pending, 1);
    DesktopWindowManagerService.setBackground(true);
    expect(tracker.background, isTrue);
    expect(tracker.releases, 0);
    DesktopWindowManagerService.setBackground(false);
    expect(tracker.background, isFalse);
    final first = DesktopWindowManagerService.shutdown();
    expect(DesktopWindowManagerService.shutdown(), same(first));
    await first;
    expect(controller.pending, 0);
    expect(tracker.releases, 1);
    expect(calls.where((e) => e == 'unregisterMethodHandler'), hasLength(1));
    if (Platform.isMacOS) {
      expect(calls, containsAllInOrder(['listen', 'cancel']));
    }
    expect(adb.calls, isEmpty);
  });
}
