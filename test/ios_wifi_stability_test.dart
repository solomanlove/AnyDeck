import 'dart:async';

import 'package:any_deck/app/settings/app_settings.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/ios/ios_connection_type.dart';
import 'package:any_deck/core/notifications/device_connection_notification_service.dart';
import 'package:any_deck/core/notifications/mac_notification_bridge.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/wireless_adb_fake.dart';

/// 使用虚拟时间验证注册表与桌面通知，不访问真实 iPhone。
void main() {
  testWidgets('Wi-Fi 恢复取消离线，重复空扫描不延长下一次宽限', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final stream = StreamController<List<DiscoveredDevice>>();
    final container = ProviderContainer(
      overrides: [
        adbServiceProvider.overrideWithValue(WirelessAdbFake()),
        discoveredDevicesProvider.overrideWith((ref) => stream.stream),
      ],
    );
    container.listen(deviceRegistryProvider, (_, _) {});
    await tester.pump();
    const phone = DiscoveredDevice(
      id: 'test-phone',
      model: 'iPhone 6s',
      status: 'device',
      isIos: true,
      iosConnectionTypes: {IosConnectionType.network},
    );
    RegisteredDevice current() => container.read(deviceRegistryProvider).single;
    Future<void> scan(List<DiscoveredDevice> devices) async {
      stream.add(devices);
      await tester.pump();
    }

    await scan([phone]);
    await scan([]);
    await tester.pump(const Duration(seconds: 25));
    expect(current().isOnline, isTrue);
    await scan([phone]);
    await tester.pump(const Duration(seconds: 6));
    expect(current().isOnline, isTrue);
    await scan([]);
    await tester.pump(const Duration(seconds: 29));
    await scan([]);
    expect(current().hasIosNetworkConnection, isTrue);
    await tester.pump(const Duration(seconds: 1));
    expect(current().isOnline, isFalse);
    expect(current().iosConnectionTypes, isEmpty);
    container.dispose();
    unawaited(stream.close());
    await tester.pump();
  });

  testWidgets('Wi-Fi 通知按 UDID 冷却五分钟，双通道仍正常通知', (tester) async {
    final bridge = _Bridge();
    final service = DeviceConnectionNotificationService(
      bridge: bridge,
      settingsGetter: () => const AppSettings(),
      bodyTextResolver: () => '设备已连接',
    );
    const phone = RegisteredDevice(
      id: 'phone',
      status: 'device',
      isOnline: true,
      isIos: true,
      iosConnectionTypes: {IosConnectionType.network},
    );
    Future<void> update(List<RegisteredDevice> devices) async {
      service.onDevicesUpdated(devices);
      await tester.pump(const Duration(seconds: 2));
    }

    await update([phone]);
    await update([]);
    await update([phone, phone.copyWith(id: 'second')]);
    expect(bridge.ids, ['conn_ios_phone', 'conn_ios_second']);
    await update([]);
    await update([
      phone.copyWith(
        iosConnectionTypes: {IosConnectionType.usb, IosConnectionType.network},
      ),
    ]);
    expect(bridge.ids.length, 3);
    await update([]);
    await tester.pump(const Duration(seconds: 287));
    await update([phone]);
    expect(bridge.ids.length, 3);
    await update([]);
    await update([phone]);
    expect(bridge.ids.length, 4);
    service.dispose();
  });
}

/// 记录已发送通知，不请求 macOS 权限。
class _Bridge extends MacNotificationBridge {
  final ids = <String>[];
  @override
  Future<String> getAuthorizationStatus() async => 'authorized';
  @override
  Future<bool> showNotification({
    required String id,
    required String title,
    String body = '',
    String subtitle = '',
    String? iconPath,
    Map<String, dynamic>? payload,
  }) async {
    ids.add(id);
    return true;
  }
}
