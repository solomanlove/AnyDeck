import 'dart:async';
import 'dart:convert';

import 'package:any_deck/core/adb/adb_result.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/device_info/device_info_service.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/features/devices/controller/device_list_name_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/wireless_adb_fake.dart';

const _serial = 'test-fold';
const _wifi = 'adb-test-fold-123456._adb-tls-connect._tcp';
const _samsung = DiscoveredDevice(
  id: _wifi,
  model: 'SM_F9710',
  status: 'device',
);
const _tag = 'SEC_FLOATING_FEATURE_SETTINGS_CONFIG_BRAND_NAME';

/// 模拟三星 Wi-Fi 发现，保留旧版设备列表中误存的型号别名。
Map<String, Object> _previousSession() => {
  'devices.history': <String>[_wifi],
  'devices.models': jsonEncode({_wifi: 'SM_F9710'}),
  'devices.aliases': jsonEncode({_wifi: 'SM F9710'}),
  'devices.overview.$_wifi': jsonEncode({
    'serial': _serial,
    'brand': 'samsung',
    'name': 'SM-F9710',
    'model': 'SM-F9710',
    'androidVersion': 'Android 17 (API 37)',
    'collectedAt': '2026-12-14T01:00:00Z',
    'storage': '20 GB',
  }),
};

/// 仅为商品名查询提供固定输出，其他连接与版本探测沿用通用桩。
class _NameAdb extends WirelessAdbFake {
  int probes = 0;
  bool hasName = true;
  final gate = Completer<void>();

  @override
  Future<AdbResult> shell(
    String deviceId,
    String command, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (!command.contains('floating_feature.xml')) {
      return super.shell(deviceId, command, timeout: timeout);
    }
    probes++;
    expect(command, contains('===PROPERTIES==='));
    expect(command, contains('ro.product.marketname'));
    expect(command, isNot(contains('dumpsys')));
    await gate.future;
    return ok(
      '===PROPERTIES===\n'
      '[ro.product.brand]: [samsung]\n'
      '[ro.product.model]: [SM-F9710]\n'
      '===SAMSUNGNAME===\n'
      '${hasName ? "<$_tag>Galaxy Z Fold8</$_tag>" : ""}\n',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(_previousSession()));

  test('仅打开列表即补齐商品名，刷新已订阅的名称并保留概览时间', () async {
    final adb = _NameAdb()..add(_wifi, _serial);
    final devices = StreamController<List<DiscoveredDevice>>();
    addTearDown(devices.close);
    final container = ProviderContainer(
      overrides: [
        adbServiceProvider.overrideWithValue(adb),
        discoveredDevicesProvider.overrideWith((ref) => devices.stream),
        deviceOverviewProvider(_wifi).overrideWith((ref) {
          fail('列表不应启动完整概览');
        }),
      ],
    );
    addTearDown(container.dispose);
    container.listen(deviceRegistryProvider, (_, _) {});
    await pumpEventQueue();
    devices.add([_samsung]);
    await pumpEventQueue();
    final phone = container.read(deviceRegistryProvider).single;
    expect(adb.probes, 0);
    final identity = container.listen(deviceListNameProvider(phone), (_, _) {});
    await pumpEventQueue();
    expect(identity.read(), anyOf('SM-F9710', 'SM F9710'));
    expect(adb.probes, 1);

    devices.add([_samsung]);
    await pumpEventQueue();
    expect(adb.probes, 1);
    adb.gate.complete();
    await pumpEventQueue();
    expect(identity.read(), 'Galaxy Z Fold8');
    final service = container.read(deviceInfoServiceProvider);
    final snapshot = await service.loadCachedSnapshot(_wifi);
    expect(snapshot?.overview.model, 'SM-F9710');
    expect(snapshot?.overview.storage, '20 GB');
    expect(snapshot?.collectedAt, DateTime.utc(2026, 12, 14, 1));
    expect(
      (await service.loadCachedDisplayIdentity(_serial)).name,
      'Galaxy Z Fold8',
    );
    identity.close();
    devices.add([]);
    await pumpEventQueue();
    devices.add([_samsung]);
    await pumpEventQueue();
    final reconnected = container.listen(
      deviceListNameProvider(container.read(deviceRegistryProvider).single),
      (_, _) {},
    );
    await pumpEventQueue();
    expect(reconnected.read(), 'Galaxy Z Fold8');
    expect(adb.probes, 1);
  });

  test('断开后不再写入晚到的商品名', () async {
    final adb = _NameAdb();
    final service = DeviceInfoService(adb);
    var active = true;
    final request = service.fillMissingProductName(
      _wifi,
      _serial,
      isActive: () => active,
    );
    await pumpEventQueue();
    expect(adb.probes, 1);
    active = false;
    adb.gate.complete();
    expect(await request, isFalse);
    expect((await service.loadFromCache(_wifi))?.name, 'SM-F9710');
  });

  test('清空别名后没有商品名时先展示型号，手动刷新重新查询', () async {
    final adb = _NameAdb()
      ..hasName = false
      ..gate.complete();
    final container = ProviderContainer(
      overrides: [adbServiceProvider.overrideWithValue(adb)],
    );
    addTearDown(container.dispose);
    const phone = RegisteredDevice(
      id: _wifi,
      serial: _serial,
      model: 'SM_F9710',
      status: 'device',
      isOnline: true,
    );
    final custom = container.listen(
      deviceListNameProvider(phone.copyWith(customName: '工作机')),
      (_, _) {},
    );
    await pumpEventQueue();
    expect(custom.read(), '工作机');
    expect(adb.probes, 0);
    custom.close();
    final row = container.listen(deviceListNameProvider(phone), (_, _) {});
    await pumpEventQueue();
    expect(adb.probes, 1);
    expect(row.read(), 'SM-F9710');
    adb.hasName = true;
    container.invalidate(deviceListNameProbeProvider);
    await pumpEventQueue();
    expect(row.read(), 'Galaxy Z Fold8');
    expect(adb.probes, 2);
  });

  test('USB 首次出现复用同序列号已有商品名，不重复查询', () async {
    final adb = _NameAdb()..gate.complete();
    final service = DeviceInfoService(adb);
    expect(await service.fillMissingProductName(_wifi, _serial), isTrue);
    expect(await service.fillMissingProductName(_serial, _serial), isFalse);
    expect(adb.probes, 1);
  });

  test('缺失商品名保留原型号和缓存，不把型号写成商品名', () async {
    final adb = _NameAdb()
      ..hasName = false
      ..gate.complete();
    final service = DeviceInfoService(adb);
    expect(await service.fillMissingProductName(_wifi, _serial), isFalse);
    expect((await service.loadCachedDisplayIdentity(_serial)).name, isNull);
    expect((await service.loadFromCache(_wifi))?.model, 'SM-F9710');
  });
}
