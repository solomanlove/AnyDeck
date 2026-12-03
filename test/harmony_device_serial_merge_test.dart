import 'dart:async';
import 'dart:convert';

import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/adb/device_discovery_tracker.dart';
import 'package:any_deck/core/adb/adb_result.dart';
import 'package:any_deck/core/emulator/harmony/harmony_emulator_identity.dart';
import 'package:any_deck/core/emulator/ios/ios_simulator_providers.dart';
import 'package:any_deck/core/harmony/hdc_service.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_adb_service.dart';

class _FakeHdcSerialService extends HdcService {
  _FakeHdcSerialService({
    this.bootSnResult,
    this.bmUdidResult,
  }) : super(executable: 'hdc');

  final String? bootSnResult;
  final String? bmUdidResult;

  @override
  Future<AdbResult> shell(
    String deviceId,
    String command, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (command.contains('ohos.boot.sn')) {
      if (bootSnResult != null) {
        return AdbResult(exitCode: 0, stdout: bootSnResult!, stderr: '');
      }
      return const AdbResult(exitCode: 1, stdout: '[Fail]param not found', stderr: '');
    }
    if (command.contains('bm get -u')) {
      if (bmUdidResult != null) {
        return AdbResult(exitCode: 0, stdout: bmUdidResult!, stderr: '');
      }
      return const AdbResult(exitCode: 1, stdout: 'fail', stderr: '');
    }
    return const AdbResult(exitCode: 0, stdout: '', stderr: '');
  }
}

class _CountingHdcDeviceService extends HdcService {
  _CountingHdcDeviceService() : super(executable: 'hdc');

  int listCallCount = 0;

  @override
  Future<List<DiscoveredDevice>> listDevices() async {
    listCallCount++;
    return const [
      DiscoveredDevice(
        id: '2UCUT23C18017189',
        status: 'device',
        model: 'HarmonyOS Device',
        product: 'HarmonyOS NEXT',
        isHarmony: true,
      ),
    ];
  }
}

/// 可控探测结果用于验证同一个 DevEco 端口被真机转发复用。
class _DevEcoHdc extends _FakeHdcSerialService {
  final queries = <Completer<AdbResult>>[];

  @override
  Future<AdbResult> run(
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) {
    expect(args, [
      '-t',
      '127.0.0.1:5555',
      'shell',
      HarmonyEmulatorIdentity.probeCommand,
    ]);
    expect(timeout, const Duration(seconds: 3));
    final query = Completer<AdbResult>();
    queries.add(query);
    return query.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('HdcService Device Serial Parsing Tests', () {
    test('子窗口不自动检测 HarmonyOS，保留显式刷新能力', () async {
      final hdc = _CountingHdcDeviceService();
      final tracker = DeviceDiscoveryTracker(
        adbService: FakeAdbService(),
        hdcService: hdc,
        isSubWindow: true,
      );
      addTearDown(tracker.dispose);

      expect(hdc.listCallCount, 0);
      final devices = await tracker.refreshHarmonyDevices();

      expect(hdc.listCallCount, 1);
      expect(devices.single.id, '2UCUT23C18017189');
      expect(tracker.currentDevices.single.isHarmony, isTrue);
    });

    test('only Connected HDC targets are online', () {
      expect(
        HdcService.connectedTargetIds([
          {'serial': '192.168.31.153:5555', 'status': 'Unknown'},
          {'serial': '192.168.31.83:5555', 'status': 'Offline'},
          {'serial': '2UCUT23C18017189', 'status': 'Connected'},
        ]),
        ['2UCUT23C18017189'],
      );
    });

    test('verbose HDC targets require explicit Connected status', () {
      expect(
        HdcService.parseConnectedTargetsWithStatus('''
192.168.31.153:5555 TCP Unknown unknown...
192.168.31.83:5555 TCP Offline localhost
2UCUT23C18017189 USB Connected localhost
192.168.31.154:5555
'''),
        ['2UCUT23C18017189'],
      );
    });

    test('parseSerialFromParamOutput extracts valid serial and ignores failures', () {
      expect(
        HdcServiceDeviceInfo.parseSerialFromParamOutput('[Fail]\n2UCUT23C18017189\n'),
        '2UCUT23C18017189',
      );
      expect(
        HdcServiceDeviceInfo.parseSerialFromParamOutput('unknown\n-\n2UCUT23C18017189'),
        '2UCUT23C18017189',
      );
      expect(
        HdcServiceDeviceInfo.parseSerialFromParamOutput('[Fail]\nfail\n-'),
        null,
      );
    });

    test('parseUdidFromBmOutput parses UDID string', () {
      expect(
        HdcServiceDeviceInfo.parseUdidFromBmOutput('udid: 70010054583239333230343734613233'),
        '70010054583239333230343734613233',
      );
      expect(
        HdcServiceDeviceInfo.parseUdidFromBmOutput('70010054583239333230343734613233'),
        '70010054583239333230343734613233',
      );
      expect(
        HdcServiceDeviceInfo.parseUdidFromBmOutput(
          'udid of current device is :\n'
          'DFBD34EBE1CCFCC79D6F21C2DD44CDD9EFEA96C325C103484F36BD6AFA44CF5B',
        ),
        'DFBD34EBE1CCFCC79D6F21C2DD44CDD9EFEA96C325C103484F36BD6AFA44CF5B',
      );
      expect(
        HdcServiceDeviceInfo.parseUdidFromBmOutput('[Fail] get udid error'),
        isNull,
      );
    });

    test('getDeviceSerial queries param and returns hardware SN for wireless target', () async {
      final hdc = _FakeHdcSerialService(bootSnResult: '2UCUT23C18017189\n');
      final sn = await hdc.getDeviceSerial('192.168.1.146:5555');
      expect(sn, '2UCUT23C18017189');
    });

    test('getDeviceSerial queries bm get -u when param lookup returns fail', () async {
      final hdc = _FakeHdcSerialService(bmUdidResult: 'udid: 70010054583239333230343734613233\n');
      final sn = await hdc.getDeviceSerial('192.168.1.146:5555');
      expect(sn, '70010054583239333230343734613233');
    });

    test('getDeviceSerial falls back to USB deviceId if param lookup fails', () async {
      final hdc = _FakeHdcSerialService();
      final sn = await hdc.getDeviceSerial('2UCUT23C18017189');
      expect(sn, '2UCUT23C18017189');
    });

    test('getDeviceSerial returns null for network device if all queries fail', () async {
      final hdc = _FakeHdcSerialService();
      final sn = await hdc.getDeviceSerial('192.168.1.146:5555');
      expect(sn, isNull);
    });
    test('parseSerialFromParamOutput ignores Please wait and error strings', () {
      expect(
        HdcServiceDeviceInfo.parseSerialFromParamOutput(
          '[E000004]:The communication channel is being established.\nPlease wait for several seconds and try again.\n2UCUT23C18017189',
        ),
        '2UCUT23C18017189',
      );
      expect(
        HdcServiceDeviceInfo.parseSerialFromParamOutput(
          'Please wait for several seconds and try again.',
        ),
        isNull,
      );
    });

    test('isGenericOrInvalidModel correctly identifies errors and valid models', () {
      expect(HdcServiceDeviceInfo.isGenericOrInvalidModel('Please wait for several seconds and try again.'), isTrue);
      expect(HdcServiceDeviceInfo.isGenericOrInvalidModel('[E000004]:The communication channel is being established.'), isTrue);
      expect(HdcServiceDeviceInfo.isGenericOrInvalidModel('Get parameter "const.product.marketing_name" fail! errNum is:106!'), isTrue);
      expect(HdcServiceDeviceInfo.isGenericOrInvalidModel('HarmonyOS Device'), isTrue);
      expect(HdcServiceDeviceInfo.isGenericOrInvalidModel('OpenHarmony'), isTrue);
      expect(HdcServiceDeviceInfo.isGenericOrInvalidModel('-'), isTrue);
      expect(HdcServiceDeviceInfo.isGenericOrInvalidModel('unknown'), isTrue);
      expect(HdcServiceDeviceInfo.isGenericOrInvalidModel('nova 12 Ultra'), isFalse);
      expect(HdcServiceDeviceInfo.isGenericOrInvalidModel('ADA-AL00U'), isFalse);
    });

    test('RegisteredDevice displayName and connectionMethodDisplay sanitize error strings', () {
      const dev = RegisteredDevice(
        id: '2UCUT23C18017189',
        status: 'device',
        model: 'Please wait for several seconds and try again.',
        isOnline: true,
        isHarmony: true,
      );
      expect(dev.displayName, '2UCUT23C18017189');
      expect(dev.connectionMethodDisplay, '2UCUT23C18017189');

      const validDev = RegisteredDevice(
        id: '2UCUT23C18017189',
        status: 'device',
        model: 'nova 12 Ultra',
        isOnline: true,
        isHarmony: true,
      );
      expect(validDev.displayName, 'nova 12 Ultra');
      expect(validDev.connectionMethodDisplay, 'nova 12 Ultra');
    });
  });

  group('Harmony Device Registry Merge Tests', () {
    test('设备注册表与侧栏共用 HDC 探测，离线保留且同端口真机无标识', () async {
      const address = '127.0.0.1:5555';
      const target = DiscoveredDevice(
        id: address,
        status: 'device',
        model: 'HarmonyOS test device',
        product: 'HarmonyOS NEXT',
        isHarmony: true,
      );
      SharedPreferences.setMockInitialValues({
        'devices.history': [address],
        'devices.tags': jsonEncode({address: ['测试机']}),
        'devices.overview.$address': jsonEncode({
          'serial': address,
          'androidVersion': 'OpenHarmony-7.0 (API 26) (emulator 7.0.0.1)',
        }),
        'devices.products': jsonEncode({address: 'HarmonyOS NEXT'}),
      });
      final discovery = StreamController<List<DiscoveredDevice>>.broadcast();
      addTearDown(discovery.close);
      final hdc = _DevEcoHdc();
      final container = ProviderContainer.test(
        overrides: [
          discoveredDevicesProvider.overrideWith((ref) => discovery.stream),
          adbServiceProvider.overrideWithValue(FakeAdbService()),
          hdcServiceProvider.overrideWithValue(hdc),
          iosRunningSimulatorCountProvider.overrideWith((ref) => Stream.value(0)),
        ],
      );
      container.listen(deviceRegistryProvider, (_, _) {});
      container.listen(runningEmulatorCountsProvider, (_, _) {});
      RegisteredDevice registered() => container.read(deviceRegistryProvider).single;

      await pumpEventQueue();
      discovery.add([target]);
      await pumpEventQueue();
      expect(registered().isEmulator, isFalse);
      hdc.queries.single.complete(const AdbResult(
        exitCode: 0,
        stdout: '  const.product.model = emulator\n',
        stderr: '',
      ));
      await pumpEventQueue();
      expect(registered().isEmulator, isTrue);
      expect(registered().tags, ['测试机']);
      expect(container.read(runningEmulatorCountsProvider).harmony, 1);

      discovery.add([]);
      await pumpEventQueue();
      expect(registered().isOnline, isFalse);
      expect(registered().isEmulator, isTrue);
      expect(container.read(runningEmulatorCountsProvider).harmony, 0);

      final reloaded = ProviderContainer.test(
        overrides: [
          discoveredDevicesProvider.overrideWith((ref) => Stream.value([])),
          hdcServiceProvider.overrideWithValue(hdc),
        ],
      );
      reloaded.listen(deviceRegistryProvider, (_, _) {});
      await pumpEventQueue();
      expect(reloaded.read(deviceRegistryProvider).single.isEmulator, isTrue);

      discovery.add([target]);
      await pumpEventQueue();
      expect(hdc.queries, hasLength(2));
      expect(registered().isOnline, isTrue);
      expect(registered().isEmulator, isFalse);
      hdc.queries.last.complete(
        const AdbResult(exitCode: 1, stdout: '', stderr: ''),
      );
      await pumpEventQueue();
      expect(container.read(runningEmulatorCountsProvider).harmony, 0);
      discovery.add([]);
      await pumpEventQueue();
      expect(registered().isEmulator, isFalse);
      expect(registered().tags, ['测试机']);

      // 即使旧概览仍有模拟器构建号，真机复用已清除的标记也不会在重启后恢复。
      final restarted = ProviderContainer.test(
        overrides: [
          discoveredDevicesProvider.overrideWith((ref) => Stream.value([])),
          hdcServiceProvider.overrideWithValue(hdc),
        ],
      );
      restarted.listen(deviceRegistryProvider, (_, _) {});
      await pumpEventQueue();
      expect(restarted.read(deviceRegistryProvider).single.isEmulator, isFalse);
    });

    test('同一地址同时被 ADB 和 HDC 发现时保留 Android 路由', () async {
      const address = '192.168.31.153:5555';
      SharedPreferences.setMockInitialValues({
        'devices.history': [address],
      });

      final container = ProviderContainer(
        overrides: [
          discoveredDevicesProvider.overrideWith((ref) => Stream.value(const [
                DiscoveredDevice(
                  id: address,
                  status: 'device',
                  model: 'Android Phone',
                  product: 'android',
                ),
                DiscoveredDevice(
                  id: address,
                  status: 'device',
                  model: 'HarmonyOS Device',
                  product: 'HarmonyOS NEXT',
                  isHarmony: true,
                ),
              ])),
          adbServiceProvider.overrideWithValue(FakeAdbService()),
          hdcServiceProvider.overrideWithValue(_FakeHdcSerialService()),
        ],
      );
      addTearDown(container.dispose);

      container.listen(deviceRegistryProvider, (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await pumpEventQueue();

      final devices = container.read(deviceRegistryProvider);
      expect(devices, hasLength(1));
      expect(devices.single.id, address);
      expect(devices.single.isHarmony, isFalse);
      expect(devices.single.model, 'Android Phone');
      expect(devices.single.product, 'android');
    });

    test('Offline Harmony USB and Wi-Fi devices with same IP merge into single device', () async {
      SharedPreferences.setMockInitialValues({
        'devices.history': ['2UCUT23C18017189', '192.168.1.146:5555'],
        'devices.products': jsonEncode({
          '2UCUT23C18017189': 'HarmonyOS NEXT',
          '192.168.1.146:5555': 'HarmonyOS NEXT',
        }),
        'devices.models': jsonEncode({
          '2UCUT23C18017189': 'HarmonyOS Device',
          '192.168.1.146:5555': 'HarmonyOS Device',
        }),
        'devices.ips': jsonEncode({
          '192.168.1.146:5555': '192.168.1.146',
        }),
        'devices.tags': jsonEncode({
          '2UCUT23C18017189': ['鸿蒙测试机'],
        }),
        'devices.overview.2UCUT23C18017189': jsonEncode({
          'name': 'nova 12 Ultra',
          'model': 'ADA-AL00U',
          'serial': '2UCUT23C18017189',
          'ipAddress': '192.168.1.146',
          'androidVersion': 'OpenHarmony-6.1.0.115 (API 23)',
        }),
        'devices.overview.192.168.1.146:5555': jsonEncode({
          'name': 'nova 12 Ultra',
          'model': 'ADA-AL00U',
          'serial': '192.168.1.146:5555',
          'ipAddress': '192.168.1.146',
          'androidVersion': 'OpenHarmony-6.1.0.115 (API 23)',
        }),
      });

      final container = ProviderContainer(
        overrides: [
          discoveredDevicesProvider.overrideWith((ref) => Stream.value(<DiscoveredDevice>[])),
          hdcServiceProvider.overrideWithValue(_FakeHdcSerialService()),
        ],
      );
      addTearDown(container.dispose);

      // 触发初始构建
      container.read(deviceRegistryProvider);

      // 等待异步 _loadFromPrefs 完成加载与合并
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await pumpEventQueue();

      final registeredDevices = container.read(deviceRegistryProvider);

      // 验证两条离线记录已合并为 1 条
      expect(registeredDevices.length, 1);
      final merged = registeredDevices.first;
      expect(merged.id, '2UCUT23C18017189');
      expect(merged.serial, '2UCUT23C18017189');
      expect(merged.isHarmony, isTrue);
      expect(merged.tags, contains('鸿蒙测试机'));
      expect(merged.wifiIp, '192.168.1.146');
      expect(merged.connections, containsAll(['2UCUT23C18017189', '192.168.1.146:5555']));
    });

    test('Polluted model cache with Please wait is cleaned automatically on registry init', () async {
      SharedPreferences.setMockInitialValues({
        'devices.history': ['2UCUT23C18017189'],
        'devices.models': jsonEncode({
          '2UCUT23C18017189': 'Please wait for several seconds and try again.',
        }),
        'devices.tags': jsonEncode({
          '2UCUT23C18017189': ['鸿蒙测试机'],
        }),
      });

      final container = ProviderContainer(
        overrides: [
          discoveredDevicesProvider.overrideWith((ref) => Stream.value(<DiscoveredDevice>[])),
          hdcServiceProvider.overrideWithValue(_FakeHdcSerialService()),
        ],
      );
      addTearDown(container.dispose);

      container.read(deviceRegistryProvider);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await pumpEventQueue();

      final registeredDevices = container.read(deviceRegistryProvider);
      expect(registeredDevices, hasLength(1));
      final dev = registeredDevices.first;
      expect(dev.model, isNot(contains('Please wait')));
      expect(dev.displayName, '2UCUT23C18017189');
      expect(dev.connectionMethodDisplay, '2UCUT23C18017189');
    });
  });
}
