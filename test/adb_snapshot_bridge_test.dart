import 'dart:async';

import 'package:any_deck/app/window/adb_snapshot_bridge.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 模拟桌面插件对单向 Channel 的转发，实际执行主窗口与子窗口的订阅协议。
void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('mixin.one/desktop_multi_window/channels');
  test('两个窗口共享一个发现源，首帧和增量只含 Android，退出逐个退订', () async {
    final handlers = <String>{};
    messenger.setMockMethodCallHandler(channel, (call) async {
      final name = call.arguments['channel'] as String;
      if (call.method == 'registerMethodHandler') {
        handlers.add(name);
      } else if (call.method == 'unregisterMethodHandler') {
        handlers.remove(name);
      } else {
        expect(handlers, contains(name));
        final response = Completer<dynamic>();
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(
            MethodCall('methodCall', call.arguments),
          ),
          (data) => response.complete(channel.codec.decodeEnvelope(data!)),
        );
        return response.future;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final source = StreamController<List<DiscoveredDevice>>();
    final container = ProviderContainer(
      overrides: [
        discoveredDevicesProvider.overrideWith((ref) => source.stream),
      ],
    );
    addTearDown(container.dispose);
    final keep = container.listen(discoveredDevicesProvider, (_, _) {});
    source.add(const [
      DiscoveredDevice(id: 'phone', status: 'device', transportId: '1'),
      DiscoveredDevice(id: 'ios', status: 'device', isIos: true),
    ]);
    await container.read(discoveredDevicesProvider.future);
    final bridge = AdbSnapshotBridge();
    await bridge.start(container);
    final a = StreamIterator(AdbSnapshotBridge.watch('a'));
    final b = StreamIterator(AdbSnapshotBridge.watch('b'));
    expect(await a.moveNext(), isTrue);
    expect(await b.moveNext(), isTrue);
    expect(a.current.single.transportId, '1');
    expect(b.current.single.id, 'phone');
    expect(handlers, hasLength(3));
    keep.close();
    await a.cancel();
    expect(handlers, hasLength(2));
    source.add(const [
      DiscoveredDevice(id: 'phone', status: 'device', transportId: '2'),
    ]);
    expect(await b.moveNext(), isTrue);
    expect(b.current.single.transportId, '2');
    await b.cancel();
    await bridge.close();
    expect(handlers, isEmpty);
    await source.close();
  }, timeout: const Timeout(Duration(seconds: 5)));
}
