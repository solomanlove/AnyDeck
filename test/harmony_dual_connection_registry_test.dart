import 'dart:async';
import 'dart:convert';

import 'package:any_deck/core/adb/adb_result.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/harmony/hdc_service.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/features/devices/model/device_list_presentation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _usb = 'USB-PHONE';
const _tcp = '192.168.1.146:5555';
final _udid = 'a' * 64;

/// 模拟真机无法读取 SN，仅能从 bm 的两行输出取得 UDID。
class _DualHdc extends HdcService {
  _DualHdc(this.same) : super(executable: 'hdc');
  final bool same;
  int queries = 0;
  final gate = Completer<void>();

  @override
  Future<AdbResult> shell(
    String deviceId,
    String command, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (command.contains('const.ohos.fullname')) {
      return const AdbResult(
        exitCode: 0,
        stdout: 'OpenHarmony-6.1\n23\nHUAWEI\nnova 12 Ultra',
        stderr: '',
      );
    }
    if (command == 'bm get -u') {
      queries++;
      await gate.future;
      final id = same || deviceId == _usb ? _udid : 'b' * 64;
      return AdbResult(
        exitCode: 0,
        stdout: 'udid of current device is :\n$id',
        stderr: '',
      );
    }
    return const AdbResult(exitCode: 1, stdout: '', stderr: '');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final (same, cold) in [(true, true), (true, false), (false, false)]) {
    test(
      cold
          ? '冷启动加载历史期间发起的 HDC 探测仍写入当前注册表'
          : same
          ? '旧 USB 标识与 TCP 的 UDID 合并并跨刷新、掉线和重启保留'
          : '同型号手机复用旧地址时按真实 UDID 分开',
      () async {
        final targets = [
          for (final id in [_tcp, _usb])
            DiscoveredDevice(
              id: id,
              status: 'device',
              model: 'nova 12 Ultra',
              product: 'HarmonyOS NEXT',
              isHarmony: true,
            ),
        ];
        SharedPreferences.setMockInitialValues({
          'harmony.wireless.autoReconnect': false,
          'devices.history': [_usb, _tcp],
          'devices.products': jsonEncode({
            for (final d in targets) d.id: d.product,
          }),
          'devices.models': jsonEncode({
            for (final d in targets) d.id: d.model,
          }),
          for (final d in targets)
            'devices.overview.${d.id}': jsonEncode({
              'serial': d.id == _usb && same ? _usb : _udid,
              'ipAddress': d.id == _usb ? '192.168.1.18' : '192.168.1.146',
              'androidVersion': 'OpenHarmony-6.1 (API 23)',
            }),
        });
        final discovery = StreamController<List<DiscoveredDevice>>.broadcast();
        addTearDown(discovery.close);
        final hdc = _DualHdc(same);
        final container = ProviderContainer.test(
          overrides: [
            discoveredDevicesProvider.overrideWith((ref) => discovery.stream),
            hdcServiceProvider.overrideWithValue(hdc),
          ],
        );
        container.listen(deviceRegistryProvider, (_, _) {});
        if (!cold) await pumpEventQueue();
        discovery.add(targets);
        await pumpEventQueue();
        hdc.gate.complete();
        await pumpEventQueue(times: 40);
        List<RegisteredDevice> devices() =>
            container.read(deviceRegistryProvider);
        if (!same) {
          expect(
            devices().map((d) => d.serial),
            unorderedEquals([_udid, 'b' * 64]),
          );
          return;
        }
        final device = devices().single;
        expect(device.serial, _udid);
        expect(device.preferredCommandId, _usb);
        expect(device.connections, unorderedEquals([_usb, _tcp]));
        expect(device.wifiIp, '192.168.1.146');
        expect(DeviceListPresentation.connections(device), [
          DeviceConnectionKind.usb,
          DeviceConnectionKind.tcp,
        ]);
        final queries = hdc.queries;
        discovery.add(targets.reversed.toList());
        await pumpEventQueue();
        expect(devices().single.serial, _udid);
        expect(hdc.queries, queries);
        discovery.add([targets.first]);
        await pumpEventQueue();
        expect(devices().single.preferredCommandId, _tcp);
        discovery.add([]);
        await pumpEventQueue();
        container.invalidate(deviceRegistryProvider);
        await pumpEventQueue();
        expect(devices().single.isOnline, isFalse);
        expect(devices().single.serial, _udid);
      },
    );
  }
}
