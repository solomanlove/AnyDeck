import 'dart:async';
import 'dart:convert';

import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/emulator/harmony/harmony_emulator_identity.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/device_context_menu_fixture.dart';

/// 从旧版设备缓存还原注册表，再检查设备管理中实际渲染的标签。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const emulatorId = '127.0.0.1:5555';
  const phoneId = '192.0.2.20:5555';
  const build = 'OpenHarmony-7.0.0.105 (API 26) (emulator 7.0.0.107(TEST))';

  test('在线 HDC 只从指定的系统属性识别模拟器', () {
    for (final output in [
      '  ohos.qemu.hvd.name = Test Phone',
      'const.product.model = Emulator',
      'const.product.name = emulator',
      'const.product.marketing_name = emulator',
      'ohos.qemu.hvd.name = \nconst.product.software.version = emulator 7.0.0.107(TEST)',
    ]) {
      expect(
        HarmonyEmulatorIdentity.matchesParameters(output),
        isTrue,
        reason: output,
      );
    }
    for (final output in [
      'ohos.qemu.hvd.name = \r\nconst.product.model = nova 12 Ultra',
      'const.product.model = Emulator Edition',
      'const.product.software.version = nova 7.0.0',
      'persist.device.name = emulator',
    ]) {
      expect(
        HarmonyEmulatorIdentity.matchesParameters(output),
        isFalse,
        reason: output,
      );
    }
  });

  testWidgets('离线鸿蒙模拟器在设备列表和设备墙显示标签，同名真机不显示', (tester) async {
    SharedPreferences.setMockInitialValues({
      'devices.history': [emulatorId, phoneId],
      'devices.products': jsonEncode({
        emulatorId: 'HarmonyOS NEXT',
        phoneId: 'HarmonyOS NEXT',
      }),
      'devices.models': jsonEncode({
        emulatorId: 'emulator',
        phoneId: 'nova 12 Ultra',
      }),
      'devices.aliases': jsonEncode({phoneId: 'emulator'}),
      'devices.overview.$emulatorId': jsonEncode({
        'serial': 'harmony-test-serial',
        'androidVersion': build,
      }),
    });
    final devices = (await tester.runAsync(_loadOfflineDevices))!;
    expect(devices, hasLength(2));
    expect(devices.every((device) => !device.isOnline), isTrue);

    await withDeviceMenu(tester, (_) async {
      void expectTag(String view, String id, Matcher count) {
        final entry = find.byKey(ValueKey('device-$view-$id'));
        expect(entry, findsOneWidget);
        expect(find.descendant(of: entry, matching: find.text('模拟器')), count);
      }

      // 默认只展示在线设备，查看历史设备前先切换筛选。
      await tester.tap(find.byKey(const Key('deviceFilter-all')));
      await tester.pumpAndSettle();
      expectTag('wall', emulatorId, findsOneWidget);
      expectTag('wall', phoneId, findsNothing);
      await tester.tap(find.byKey(const Key('deviceView-list')));
      await tester.pumpAndSettle();
      expectTag('row', emulatorId, findsOneWidget);
      expectTag('row', phoneId, findsNothing);
    }, devices: devices);
  });

  test('旧版缓存按鸿蒙型号或构建标记恢复模拟器并保留已确认的端点', () async {
    const modelOnly = '127.0.0.1:5560';
    const buildOnly = '127.0.0.1:5561';
    const confirmed = '127.0.0.1:5562';
    const android = '192.0.2.21:5555';
    SharedPreferences.setMockInitialValues({
      'devices.history': [modelOnly, buildOnly, confirmed, android],
      'devices.harmonyEmulators.v1': [confirmed],
      'devices.models': jsonEncode({
        modelOnly: ' Emulator ',
        android: 'emulator',
      }),
      'devices.products': jsonEncode({
        modelOnly: 'HarmonyOS NEXT',
        buildOnly: 'HarmonyOS NEXT',
        android: 'android',
      }),
      'devices.androidVersions': jsonEncode({buildOnly: build}),
    });
    final devices = await _loadOfflineDevices();
    expect(
      devices.where((device) => device.isEmulator).map((device) => device.id),
      unorderedEquals([modelOnly, buildOnly, confirmed]),
    );
    expect(
      devices.singleWhere((device) => device.id == android).isEmulator,
      isFalse,
    );
  });

  for (final online in [false, true]) {
    test(online ? '在线真机优先于历史通道的模拟器标记' : '同一鸿蒙模拟器的离线通道合并后保留标签', () {
      const serial = 'harmony-test-serial';
      final device = DeviceRegistryMerger.mergeDevices(
        activeDevices: [
          if (online)
            const DiscoveredDevice(
              id: serial,
              status: 'device',
              isHarmony: true,
            ),
        ],
        historyIds: [serial, emulatorId],
        serialMap: {emulatorId: serial},
        harmonyEmulatorIds: {emulatorId},
        products: {serial: 'HarmonyOS NEXT', emulatorId: 'HarmonyOS NEXT'},
        models: {},
        aliases: {},
        ipAddresses: {},
        androidVersions: {},
        sdkVersions: {},
        remarks: {},
        tags: {},
        checkedIds: {},
      ).single;

      expect(device.id, serial);
      expect(device.isEmulator, !online);
    });
  }
}

/// 等待真实注册表发布磁盘快照，并在挂载测试界面前释放其订阅。
Future<List<RegisteredDevice>> _loadOfflineDevices() async {
  final registry = ProviderContainer(
    overrides: [
      discoveredDevicesProvider.overrideWith((ref) => Stream.value([])),
    ],
  );
  final loaded = Completer<List<RegisteredDevice>>();
  try {
    registry.listen(deviceRegistryProvider, (_, devices) {
      if (devices.isNotEmpty && !loaded.isCompleted) loaded.complete(devices);
    }, fireImmediately: true);
    return await loaded.future.timeout(const Duration(seconds: 5));
  } finally {
    registry.dispose();
  }
}
