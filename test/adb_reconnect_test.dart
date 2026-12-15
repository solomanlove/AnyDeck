import 'dart:async';

import 'package:any_deck/core/adb/wireless/adb_mdns_discovery.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/core/providers/modules/adb_reconnect_provider.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/wireless_adb_fake.dart';

/// 使用实际无线编排和模拟时钟，不向局域网发出命令。
const _phone = RegisteredDevice(
  id: 'PHONE',
  serial: 'PHONE',
  status: 'offline',
  isOnline: false,
  ipAddress: '192.168.1.8',
);

class _Registry extends DeviceRegistryNotifier {
  @override
  List<RegisteredDevice> build() => [
    _phone,
    _phone.copyWith(id: 'OTHER', serial: 'OTHER'),
  ];
  void publish(RegisteredDevice device) => state = [device];
}

ProviderContainer _container(WirelessAdbFake adb) => ProviderContainer(
  overrides: [
    adbServiceProvider.overrideWithValue(adb),
    deviceRegistryProvider.overrideWith(_Registry.new),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('按设备授权，离线有限退避，网络恢复合并并只发现新地址，关闭后停止', () {
    fakeAsync((clock) {
      final adb = WirelessAdbFake();
      final c = _container(adb);
      final controller = c.read(adbReconnectProvider.notifier);
      final events = StreamController<void>();
      controller.bindEvents(events.stream);
      clock.elapse(const Duration(minutes: 2));
      expect(adb.calls, isEmpty);
      unawaited(controller.setEnabled('PHONE', true));
      for (final delay in [2, 5, 10, 30, 60]) {
        final count = controller.attempts;
        clock.elapse(Duration(seconds: delay - 1));
        expect(controller.attempts, count);
        clock.elapse(const Duration(seconds: 1));
        expect(controller.attempts, count + 1);
      }
      clock.elapse(const Duration(minutes: 5));
      expect(controller.attempts, 5);
      expect(controller.pending, 0);
      adb.calls.clear();
      adb.mdns =
          'adb-OTHER-p _adb-tls-connect._tcp 192.168.1.8:33001\n'
          'adb-PHONE-p _adb-tls-connect._tcp 192.168.2.9:33002';
      adb.add('192.168.2.9:33002', 'PHONE', connected: false);
      events.add(null);
      events.add(null);
      clock.elapse(const Duration(seconds: 3));
      expect(controller.networkEvents, 1);
      expect(controller.successes, 1);
      expect(
        adb.calls.where((a) => a.first == 'connect').single.last,
        '192.168.2.9:33002',
      );
      expect(adb.calls.expand((a) => a), isNot(contains('tcpip')));
      final registry = c.read(deviceRegistryProvider.notifier) as _Registry;
      registry.publish(
        _phone.copyWith(isOnline: true, connections: ['192.168.2.9:33002']),
      );
      clock.flushMicrotasks();
      expect(controller.pending, 0);
      registry.publish(_phone);
      clock.flushMicrotasks();
      expect(controller.pending, 1);
      unawaited(controller.setEnabled('PHONE', false));
      clock.elapse(const Duration(minutes: 2));
      expect(controller.attempts, 6);
      c.dispose();
      clock.flushMicrotasks();
      expect(events.hasListener, isFalse);
    });
  });

  test('仅唤醒时仍能使用同网段已授权 TCP，退出后无重试', () {
    fakeAsync((clock) {
      final adb = WirelessAdbFake()
        ..add('192.168.1.8:5555', 'PHONE', connected: false);
      final c = _container(adb);
      final controller = c.read(adbReconnectProvider.notifier);
      final events = StreamController<String>();
      controller.bindEvents(events.stream);
      unawaited(controller.setEnabled('PHONE', true));
      events.add('wake');
      clock.elapse(const Duration(seconds: 3));
      expect(controller.successes, 1);
      expect(
        adb.calls.where((a) => a.first == 'connect').single.last,
        '192.168.1.8:5555',
      );
      controller.stop();
      events.add('network');
      clock.elapse(const Duration(minutes: 4));
      expect(controller.attempts, 1);
      c.dispose();
    });
  });

  test('重启恢复授权，拒绝以地址或模拟器为身份', () async {
    final adb = WirelessAdbFake();
    final c = _container(adb);
    await c.read(adbReconnectProvider.notifier).setEnabled('PHONE', true);
    c.dispose();
    final restored = _container(adb);
    addTearDown(restored.dispose);
    restored.read(adbReconnectProvider);
    await Future<void>.delayed(Duration.zero);
    expect(restored.read(adbReconnectProvider), {'PHONE'});
    expect(
      reconnectIdentity(_phone.copyWith(serial: '192.168.1.8:5555')),
      isNull,
    );
    expect(reconnectIdentity(_phone.copyWith(id: 'emulator-5554')), isNull);
  });

  test('配对和连接共用一次查询，名称带空格，拒绝错误端口和非法地址', () async {
    final adb = WirelessAdbFake()
      ..mdns = '''
adb-QR (2) _adb-tls-pairing._tcp. 192.168.1.8:37000
adb-PHONE _adb-tls-connect._tcp 192.168.1.8:37001
adb-PHONE _adb._tcp 192.168.1.8:5555
adb-X _adb._tcp 192.168.1.8:65536
adb-Y _adb._tcp 999.1.1.1:0
''';
    final service = AdbMdnsDiscovery(adb);
    final results = await Future.wait([
      service.discover(),
      AdbMdnsDiscovery(adb).discover(pairing: true),
    ]);
    expect(results.first, hasLength(2));
    expect(results.last.single.name, 'adb-QR (2)');
    expect(service.queries, 1);
    expect(service.tcp, 1);
    expect(service.tls, 1);
    final stale = service.discover();
    service.invalidate();
    expect(await stale, isEmpty);
  });
}
