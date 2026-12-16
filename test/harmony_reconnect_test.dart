import 'dart:async';
import 'dart:convert';

import 'package:any_deck/app/settings/app_settings_controller.dart';
import 'package:any_deck/core/adb/adb_result.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/harmony/hdc_service.dart';
import 'package:any_deck/core/harmony/wireless/harmony_reconnect.dart';
import 'package:any_deck/core/providers/modules/device_tracking_providers.dart';
import 'package:any_deck/core/providers/modules/harmony_wireless_connection_provider.dart';
import 'package:any_deck/core/providers/modules/service_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _a = '192.168.1.5:5555';
const _b = '192.168.1.6:5555';
const _usb = DiscoveredDevice(id: 'USB1', status: 'device', isHarmony: true);
const _ok = AdbResult(exitCode: 0, stdout: '', stderr: '');

/// 模拟手机端口重启、换址和身份读取，避免访问真实设备。
class _Hdc extends HdcService {
  _Hdc() : super(executable: 'hdc');
  final commands = <String>[];
  final serials = {'USB1': 'PHONE1', _a: 'PHONE1', _b: 'PHONE2'};
  final failed = <String>{};
  String ready = 'USB1 USB Connected localhost';
  String ip = '192.168.1.5';
  Completer<AdbResult>? pending;

  @override
  Future<AdbResult> run(
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final cmd = args.join(' ');
    commands.add(cmd);
    if (cmd == 'list targets -v') {
      return AdbResult(exitCode: 0, stdout: ready, stderr: '');
    }
    if (failed.contains(cmd)) {
      return const AdbResult(exitCode: 1, stdout: '', stderr: 'offline');
    }
    if (cmd == 'tconn $_a' && pending != null) return pending!.future;
    return _ok;
  }

  @override
  Future<AdbResult> shell(
    String deviceId,
    String command, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final output = command == 'ifconfig wlan0'
        ? 'inet addr:$ip'
        : serials[deviceId] ?? '';
    return AdbResult(exitCode: 0, stdout: output, stderr: '');
  }
}

void main() {
  late _Hdc hdc;
  late StreamController<List<DiscoveredDevice>> devices;
  late StreamController<String> events;
  late ProviderContainer container;
  late HarmonyWirelessNotifier notifier;
  final provider = harmonyWirelessConnectionProvider;

  Future<void> start(
    WidgetTester tester, {
    bool usb = false,
    bool sub = false,
    Map<String, String> history = const {},
  }) async {
    SharedPreferences.setMockInitialValues({
      'harmony.wireless.autoUsb': usb,
      'harmony.wireless.history': history.entries
          .map((e) => jsonEncode({'deviceSerial': e.key, 'address': e.value}))
          .toList(),
    });
    hdc = _Hdc();
    devices = StreamController();
    events = StreamController.broadcast();
    container = ProviderContainer(
      overrides: [
        windowIdProvider.overrideWithValue(sub ? 'child' : ''),
        hdcServiceProvider.overrideWithValue(hdc),
        discoveredDevicesProvider.overrideWith((ref) => devices.stream),
      ],
    );
    HarmonyWirelessNotifier.attach(container, events.stream);
    notifier = container.read(provider.notifier);
    await tester.pump();
  }

  test('只接纳私网 TCP Ready 候选并归一化映射地址', () {
    expect(
      harmonyReadyAddresses(
        '$_a TCP Ready x\n::ffff:$_b TCP Ready\n$_a TCP Connected\n$_b USB Ready\n127.0.0.1:5555 TCP Ready\n8.8.8.8:5555 TCP Ready',
      ),
      [_a, _b],
    );
  });

  testWidgets('默认不打开端口，启用后建立绑定，手动断开后唤醒不重连', (tester) async {
    await start(tester);
    devices.add([_usb]);
    await tester.pump(const Duration(seconds: 2));
    expect(hdc.commands, isEmpty);
    await notifier.setAutoUsb(true);
    await tester.pump(const Duration(seconds: 2));
    expect(hdc.commands, [
      'list targets -v',
      '-t USB1 tmode port 5555',
      'tconn $_a',
    ]);
    expect(container.read(provider).history.single.deviceSerial, 'PHONE1');
    await notifier.disconnect(_a);
    events.add('wake');
    await tester.pump();
    await tester.pump(const Duration(minutes: 4));
    expect(hdc.commands.last, 'tconn $_a -remove');
    container.dispose();
  });

  testWidgets('端口开启后 USB 暂离仍能重试，不重复打开端口', (tester) async {
    await start(tester, usb: true);
    hdc.failed.add('tconn $_a');
    devices.add([_usb]);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    devices.add([]);
    hdc.failed.clear();
    await tester.pump(const Duration(seconds: 6));
    expect(hdc.commands, [
      'list targets -v',
      '-t USB1 tmode port 5555',
      'tconn $_a',
      'tconn $_a',
    ]);
    expect(container.read(provider).history.single.address, _a);
    container.dispose();
  });

  testWidgets('多台设备分别重连，网络恢复跳过退避并保留在线通道', (tester) async {
    await start(tester, history: {'PHONE1': _a, 'PHONE2': _b});
    hdc.failed.add('tconn $_a');
    await tester.pump(const Duration(seconds: 1));
    expect(hdc.commands.take(2), ['tconn $_a', 'tconn $_b']);
    devices.add([
      const DiscoveredDevice(id: _b, status: 'device', isHarmony: true),
    ]);
    events.add('network');
    events.add('wake');
    hdc.failed.clear();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(hdc.commands.where((c) => c.startsWith('tconn')), [
      'tconn $_a',
      'tconn $_b',
      'tconn $_a',
    ]);
    container.dispose();
  });

  testWidgets('换址发现拒绝其他身份，仅保存正确的新地址', (tester) async {
    await start(tester, history: {'PHONE1': _a});
    hdc.failed.add('tconn $_a');
    const next = '192.168.1.7:5555';
    hdc.serials[next] = 'PHONE1';
    hdc.ready = '$_b TCP Ready x\n$next TCP Ready x';
    await tester.pump(const Duration(seconds: 1));
    expect(hdc.commands, contains('tconn $_b -remove'));
    expect(container.read(provider).history.single.address, next);
    container.dispose();
  });

  testWidgets('在途关闭开关撤销连接，停止所有重试', (tester) async {
    await start(tester, history: {'PHONE1': _a});
    hdc.pending = Completer();
    await tester.pump(const Duration(seconds: 1));
    await notifier.setAutoReconnect(false);
    hdc.pending!.complete(_ok);
    await tester.pump();
    await tester.pump(const Duration(minutes: 10));
    expect(hdc.commands, ['tconn $_a', 'tconn $_a -remove']);
    container.dispose();
  });

  testWidgets('子窗口不执行重连', (tester) async {
    await start(tester, sub: true, usb: true, history: {'PHONE1': _a});
    events.add('wake');
    await tester.pump(const Duration(seconds: 10));
    expect(hdc.commands, isEmpty);
    container.dispose();
  });

  testWidgets('未确认的 UART 不自动开端口', (tester) async {
    await start(tester, usb: true);
    hdc.ready = 'USB1 UART Connected localhost';
    devices.add([_usb]);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(hdc.commands, ['list targets -v']);
    container.dispose();
  });

  testWidgets('连续失败超过五次仍可在手机上线后恢复', (tester) async {
    await start(tester, history: {'PHONE1': _a});
    hdc.failed.add('tconn $_a');
    await tester.pump(const Duration(minutes: 5));
    expect(
      hdc.commands.where((cmd) => cmd == 'tconn $_a').length,
      greaterThan(5),
    );
    hdc.failed.clear();
    await tester.pump(const Duration(seconds: 122));
    expect(container.read(provider).messageKey, 'harmonyConnectSuccess');
    container.dispose();
  });

  testWidgets('USB 在线换网优先使用新地址，旧地址不再保留', (tester) async {
    await start(tester, history: {'PHONE1': _a});
    hdc.ip = '192.168.1.6';
    hdc.serials[_b] = 'PHONE1';
    devices.add([_usb]);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(hdc.commands, ['tconn $_b']);
    expect(container.read(provider).history.single.address, _b);
    container.dispose();
  });

  testWidgets('删除记录后即使发生唤醒也不再重试', (tester) async {
    await start(tester, history: {'PHONE1': _a});
    await notifier.removeHistory(_a);
    events.add('wake');
    await tester.pump();
    await tester.pump(const Duration(minutes: 3));
    expect(hdc.commands, isEmpty);
    container.dispose();
  });

  testWidgets('USB 和 TCP 已同时在线时核对身份并补齐绑定', (tester) async {
    await start(tester, usb: true);
    devices.add([
      _usb,
      const DiscoveredDevice(id: _a, status: 'device', isHarmony: true),
    ]);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(hdc.commands, isEmpty);
    expect(container.read(provider).history.single.deviceSerial, 'PHONE1');
    container.dispose();
  });
}
