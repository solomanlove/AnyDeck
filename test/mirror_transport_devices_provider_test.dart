import 'dart:async';

import 'package:any_deck/app/settings/app_settings_controller.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/core/scrcpy/mirror_transport_devices_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 真实 Provider 生命周期，跨窗口通道替换为可控流。
void main() {
  test('子窗口共享主窗口订阅，不创建 Tracker 或 ADB 服务，关窗释放', () async {
    var calls = 0;
    final events = StreamController<List<DiscoveredDevice>>();
    final container = ProviderContainer(overrides: [
      windowIdProvider.overrideWithValue('mirror-test'),
      mirrorSnapshotSourceProvider.overrideWithValue((id) {
        expect(id, 'mirror-test');
        calls++;
        return events.stream;
      }),
    ]);
    final updates = <List<DiscoveredDevice>>[];
    container.listen(mirrorTransportDevicesProvider, (_, next) {
      if (next.hasValue) updates.add(next.requireValue);
    });
    container.listen(mirrorTransportDevicesProvider, (_, _) {});
    events.add(const [DiscoveredDevice(id: 'phone', status: 'device')]);
    await Future<void>.delayed(Duration.zero);
    expect(updates.last.single.id, 'phone');
    expect(calls, 1);
    expect(container.read(deviceDiscoveryTrackerProvider.exists), isFalse);
    expect(container.read(adbServiceProvider.exists), isFalse);
    container.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(events.hasListener, isFalse);
    await events.close();
  });
}
