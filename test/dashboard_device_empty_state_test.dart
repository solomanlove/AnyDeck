import 'dart:async';

import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/features/devices/widgets/device_wall_card.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/device_context_menu_fixture.dart';

/// 发现流尚未发布首条快照和已明确返回空列表时，设备管理应展示相同的空态。
void main() {
  for (final language in ['zh', 'en']) {
    testWidgets('仅有离线历史时，在线设备墙和列表显示暂无设备 $language', (tester) async {
      final discovery = StreamController<List<DiscoveredDevice>>();
      addTearDown(discovery.close);
      final zh = language == 'zh';
      void expectEmpty() {
        expect(find.text(zh ? '暂无设备' : 'No devices'), findsOneWidget);
        expect(find.text(zh ? '正在扫描设备' : 'Scanning devices'), findsNothing);
        final empty = find.byKey(const Key('deviceListEmpty'));
        expect(empty, findsOneWidget);
        expect(
          find.descendant(of: empty, matching: find.byType(Icon)),
          findsNothing,
        );
      }

      await withDeviceMenu(
        tester,
        (fixture) async {
          expectEmpty();
          await tester.tap(find.byKey(const Key('deviceFilter-all')));
          await tester.pumpAndSettle();
          expect(find.byType(DeviceWallCard), findsOneWidget);
          await tester.tap(find.byKey(const Key('deviceFilter-online')));
          await tester.pumpAndSettle();
          expectEmpty();

          await tester.tap(find.byKey(const Key('deviceView-list')));
          await tester.pumpAndSettle();
          expectEmpty();
          discovery.add([]);
          await tester.pumpAndSettle();
          expectEmpty();

          // 注册表重新出现在线设备后，列表应自动恢复，无需切换筛选。
          fixture.registry.state = [deviceMenuOffline, deviceMenuAndroid];
          await tester.pumpAndSettle();
          expect(find.text(zh ? '暂无设备' : 'No devices'), findsNothing);
          expect(find.text(deviceMenuAndroid.displayName), findsOneWidget);
          expect(find.text(deviceMenuOffline.displayName), findsNothing);
          fixture.registry.disconnect(deviceMenuAndroid.id);
          await tester.pumpAndSettle();
          expectEmpty();
        },
        devices: const [deviceMenuOffline],
        discoveryStream: discovery.stream,
        language: language,
        brightness: zh ? Brightness.light : Brightness.dark,
      );
    });
  }

  testWidgets('无历史设备时显示暂无设备，搜索无匹配仍可清除筛选', (tester) async {
    await withDeviceMenu(tester, (_) async {
      expect(find.text('暂无设备'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('deviceListSearch')), 'abc');
      await tester.pumpAndSettle();
      expect(find.text('没有匹配的设备'), findsOneWidget);
      await tester.tap(find.byKey(const Key('deviceResetFilters')));
      await tester.pumpAndSettle();
      expect(find.text('暂无设备'), findsOneWidget);
    }, devices: const []);
  });

  testWidgets('设备发现失败时显示错误，恢复后重新显示暂无设备', (tester) async {
    final discovery = StreamController<List<DiscoveredDevice>>();
    addTearDown(discovery.close);
    await withDeviceMenu(
      tester,
      (_) async {
        expect(find.text('暂无设备'), findsOneWidget);
        discovery.addError(StateError('discovery failed'));
        await tester.pumpAndSettle();
        expect(find.text('ADB 不可用'), findsOneWidget);
        expect(find.text('暂无设备'), findsNothing);
        discovery.add([]);
        await tester.pumpAndSettle();
        expect(find.text('ADB 不可用'), findsNothing);
        expect(find.text('暂无设备'), findsOneWidget);
      },
      devices: const [],
      discoveryStream: discovery.stream,
    );
  });
}
