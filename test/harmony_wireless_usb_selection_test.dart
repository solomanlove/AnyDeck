import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/features/devices/widgets/harmony_wireless_connection_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/device_context_menu_fixture.dart';

/// 使用设备注册表发布新的设备实例，复现配对弹窗打开期间的后台刷新。
void main() {
  testWidgets('鸿蒙 USB 选择跨刷新保留，拔出后切换到剩余设备', (tester) async {
    const second = RegisteredDevice(
      id: 'second',
      connections: ['usb-b', '192.0.2.2:5555'],
      model: '第二台',
      status: 'device',
      isOnline: true,
      isHarmony: true,
    );
    await withDeviceMenu(tester, (fixture) async {
      showDialog<void>(
        context: tester.element(
          find.byKey(const ValueKey('device-wall-second')),
        ),
        builder: (_) => const Dialog(
          child: SizedBox(width: 500, child: HarmonyWirelessConnectionView()),
        ),
      );
      await tester.pumpAndSettle();
      final firstLabel = find.text('鸿蒙设备 (harmony-device)');
      final secondLabel = find.text('第二台 (usb-b)');
      await tester.tap(firstLabel);
      await tester.pumpAndSettle();
      await tester.tap(secondLabel.last);
      await tester.pumpAndSettle();

      fixture.registry.toggleCheck(second.id);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(secondLabel.hitTestable(), findsOneWidget);

      fixture.registry.disconnect(second.id);
      await tester.pumpAndSettle();
      expect(firstLabel.hitTestable(), findsOneWidget);
      fixture.registry.remove(deviceMenuHarmony.id);
      await tester.pumpAndSettle();
      expect(find.text('未检测到通过 USB 连接的鸿蒙设备'), findsOneWidget);
      expect(tester.takeException(), isNull);
      Navigator.pop(tester.element(find.byType(HarmonyWirelessConnectionView)));
      await tester.pumpAndSettle();
    }, devices: [deviceMenuHarmony, second]);
  });
}
