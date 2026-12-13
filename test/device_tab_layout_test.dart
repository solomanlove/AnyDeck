import 'dart:convert';

import 'package:any_deck/features/overview/controller/device_tabs_controller.dart';
import 'package:any_deck/features/overview/model/device_tab_layout.dart';
import 'package:any_deck/features/overview/model/platform_distribution_type.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 仅验证本地主窗口布局，不依赖设备发现、平台通道或原生工具。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const android = PlatformDistributionType.android;
  const harmony = PlatformDistributionType.harmony;
  const ios = PlatformDistributionType.ios;

  for (final (platform, ids) in [
    (android, [0, 1, 2, 6, 3, 4, 9, 7, 5, 10, 11, 15]),
    (harmony, [0, 1, 2, 6, 3, 4, 9, 7, 5, 10, 11]),
    (ios, [0, 1, 2, 6, 3, 4, 7, 9]),
  ]) {
    test('${platform.displayName} 保留默认顺序，最少一个、最多全部', () {
      var layout = DeviceTabLayout.defaults(platform);
      expect(layout.visible, ids);
      expect(layout.setVisible(-1, false), same(layout));
      for (final id in ids) {
        layout = layout.setVisible(id, false);
      }
      expect(layout.visible, [ids.last]);
      expect(layout.canHide(ids.last), isFalse);
      expect(layout.setVisible(ids.last, false), same(layout));
      expect(layout.firstAvailable(online: true), ids.last);
      expect(
        layout.firstAvailable(online: false),
        platform == android ? 15 : 0,
      );
      expect(layout.showAll().visible, ids);
    });

    test('${platform.displayName} 过滤旧编号和损坏数据，补回缺少的工具', () {
      final current = DeviceTabLayout.decode(
        platform,
        jsonEncode({
          'order': [3, -1, 3, '7', 8, 13, null, 999],
          'hidden': [8, '1', -1, 13, 999, ...ids],
        }),
      );
      expect(current.order, [3, ...ids.where((id) => id != 3)]);
      expect(current.visible, [3]);
      expect(current.firstAvailable(online: false), 0);
      expect(current.hidden.length, ids.length - 1);
      expect(DeviceTabLayout.decode(platform, current.encode()).visible, [3]);
      for (final raw in ['{', '[]', '{}', '{"order":false,"hidden":null}']) {
        expect(DeviceTabLayout.decode(platform, raw).isDefault, isTrue);
      }
    });
  }

  test('侧栏仅移动显示项，管理列表可移动隐藏项，全部显示保留自定义位置', () {
    final initial = DeviceTabLayout.defaults(ios).setVisible(1, false);
    final moved = initial.reorder(0, 2, visibleOnly: true);
    expect(moved.order, [2, 1, 6, 0, 3, 4, 7, 9]);
    expect(moved.visible, [2, 6, 0, 3, 4, 7, 9]);
    expect(moved.reorder(2, 0, visibleOnly: true).order, initial.order);
    expect(moved.reorder(1, 7).showAll().visible, [2, 6, 0, 3, 4, 7, 9, 1]);
    expect(moved.reorder(-1, 2), same(moved));
    expect(moved.reorder(6, 7, visibleOnly: true), same(moved));
  });

  test('在线权限与标签是否显示分离，离线优先选择已有能力', () {
    final tabs = DeviceTabLayout.defaults(android).setVisible(0, false);
    expect(tabs.canOpen(0, online: true), isTrue);
    expect(tabs.firstAvailable(online: false), 1);
    expect(tabs.canOpen(3, online: false), isFalse);
    expect(DeviceTabLayout.defaults(ios).canOpen(5, online: true), isFalse);
    expect(
      DeviceTabLayout.defaults(harmony).canOpen(15, online: true),
      isFalse,
    );
    expect(
      DeviceTabLayout.defaults(harmony).canOpen(1, online: false),
      isFalse,
    );
  });

  test('快速修改三个平台后，新容器独立恢复；重置只作用于一个平台', () async {
    SharedPreferences.setMockInitialValues({});
    final first = ProviderContainer.test();
    await restoreDeviceTabs(first);
    final a = first.read(deviceTabsProvider(android).notifier);
    final h = first.read(deviceTabsProvider(harmony).notifier);
    final i = first.read(deviceTabsProvider(ios).notifier);
    final writes = [
      a.reorder(11, 0),
      a.setVisible(1, false),
      a.showAll(),
      a.setVisible(0, false),
      h.setVisible(2, false),
      h.reorder(2, 1),
      i.reorder(7, 0),
      i.setVisible(3, false),
    ];
    expect(first.read(deviceTabsProvider(android)).visible.first, 15);
    expect(await Future.wait(writes), everyElement(isTrue));
    final second = ProviderContainer.test();
    await restoreDeviceTabs(second);
    for (final platform in PlatformDistributionType.values) {
      expect(
        second.read(deviceTabsProvider(platform)).encode(),
        first.read(deviceTabsProvider(platform)).encode(),
      );
    }
    expect(second.read(deviceTabsProvider(ios)).visible.first, 9);
    await second.read(deviceTabsProvider(harmony).notifier).reset();
    final third = ProviderContainer.test();
    await restoreDeviceTabs(third);
    expect(third.read(deviceTabsProvider(harmony)).isDefault, isTrue);
    expect(third.read(deviceTabsProvider(android)).hidden, {0});
    expect(third.read(deviceTabsProvider(ios)).hidden, {3});
  });
}
