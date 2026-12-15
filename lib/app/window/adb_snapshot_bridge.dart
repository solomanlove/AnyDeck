import 'dart:async';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/modules/device_tracking_providers.dart';
import '../../core/adb/discovered_device.dart';

/// 主窗口独占 ADB 监听。投屏引擎仅订阅带版本号的 Android 快照。
class AdbSnapshotBridge {
  static const _host = WindowMethodChannel(
    'any_deck/adb_snapshots',
    mode: ChannelMode.unidirectional,
  );
  static WindowMethodChannel _client(String token) => WindowMethodChannel(
    'any_deck/adb_snapshots/$token',
    mode: ChannelMode.unidirectional,
  );
  final _clients = <String>{};
  ProviderSubscription<AsyncValue<List<DiscoveredDevice>>>? _subscription;
  int _version = 0;

  Map<String, Object> _encode(List<DiscoveredDevice> devices) => {
    'version': ++_version,
    'devices': [
      for (final d in devices)
        if (!d.isHarmony && !d.isIos)
          [d.id, d.status, d.model, d.product, d.transportId],
    ],
  };

  Future<void> start(ProviderContainer container) async {
    await _host.setMethodCallHandler((call) async {
      final token = call.arguments as String;
      if (call.method == 'unsubscribe') {
        _remove(token);
        return null;
      }
      if (call.method != 'subscribe') return null;
      _clients.add(token);
      // 跟随 Provider 重建，切换工具路径后也继续向现有窗口转发。
      _subscription ??= container.listen(discoveredDevicesProvider, (_, next) {
        final devices = next.value;
        if (devices == null) return;
        if (_clients.isEmpty) return;
        final data = _encode(devices);
        for (final client in _clients.toList()) {
          unawaited(_send(client, data));
        }
      });
      final latest = container.read(discoveredDevicesProvider).value;
      return _encode(
        latest ?? container.read(deviceDiscoveryTrackerProvider).currentDevices,
      );
    });
  }

  Future<void> _send(String token, Map<String, Object> data) async {
    try {
      await _client(token)
          .invokeMethod<void>('snapshot', data)
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      _remove(token);
    }
  }

  void _remove(String token) {
    _clients.remove(token);
    if (_clients.isEmpty) {
      _subscription?.close();
      _subscription = null;
    }
  }

  Future<void> close() async {
    _clients.clear();
    _subscription?.close();
    _subscription = null;
    await _host.setMethodCallHandler(null);
  }

  /// 每次订阅使用独立令牌，旧窗口的迟到取消不会删除新订阅。
  static Stream<List<DiscoveredDevice>> watch(String id) {
    final token = '$id-${DateTime.now().microsecondsSinceEpoch}';
    final channel = _client(token);
    final output = StreamController<List<DiscoveredDevice>>();
    var version = -1;
    var closed = false;
    Timer? retry;
    void receive(dynamic data) {
      if (closed || data is! Map || (data['version'] as int) <= version) return;
      version = data['version'] as int;
      output.add([
        for (final row in data['devices'] as List)
          DiscoveredDevice(
            id: row[0],
            status: row[1],
            model: row[2],
            product: row[3],
            transportId: row[4],
          ),
      ]);
    }

    Future<void> unsubscribe() async {
      try {
        await _host
            .invokeMethod<void>('unsubscribe', token)
            .timeout(const Duration(seconds: 3));
      } catch (_) {
        // 主窗口已退出。
      }
    }

    Future<void> subscribe() async {
      try {
        await channel.setMethodCallHandler((call) async {
          receive(call.arguments);
          return null;
        });
        if (closed) {
          await channel.setMethodCallHandler(null);
          return;
        }
        final initial = await _host
            .invokeMethod('subscribe', token)
            .timeout(const Duration(seconds: 5));
        if (closed) {
          await unsubscribe();
          return;
        }
        receive(initial);
      } catch (e) {
        if (!closed) {
          debugPrint('ADB snapshot subscription: $e');
          retry = Timer(const Duration(seconds: 5), subscribe);
        }
      }
    }

    output.onListen = subscribe;
    output.onCancel = () async {
      closed = true;
      retry?.cancel();
      await channel.setMethodCallHandler(null);
      await unsubscribe();
    };
    return output.stream;
  }
}
