import '../adb_service.dart';
import 'adb_wireless_state.dart';

/// 同一 ADB 服务共享在途查询。动态端口不跨轮缓存，网络变化后抛弃旧结果。
class AdbMdnsDiscovery {
  AdbMdnsDiscovery._(this._adb);
  static final _instances = Expando<AdbMdnsDiscovery>();
  factory AdbMdnsDiscovery(AdbService adb) =>
      _instances[adb] ??= AdbMdnsDiscovery._(adb);

  final AdbService _adb;
  Future<List<AdbMdnsEndpoint>>? _pending;
  int queries = 0;
  int failures = 0;
  int tls = 0;
  int tcp = 0;
  int _epoch = 0;

  void invalidate() {
    _epoch++;
    _pending = null;
    tls = tcp = 0;
  }

  Future<List<AdbMdnsEndpoint>> discover({bool pairing = false}) async {
    final all = await (_pending ??= _query(_epoch));
    return all.where((e) => e.isPairing == pairing).toList();
  }

  Future<List<AdbMdnsEndpoint>> _query(int epoch) async {
    try {
      queries++;
      final result = await _adb.run([
        'mdns',
        'services',
      ], timeout: const Duration(seconds: 3));
      if (_epoch != epoch) return [];
      if (!result.isSuccess) {
        failures++;
        return [];
      }
      final all = AdbMdnsEndpoint.parse(result.stdout);
      tls = all.where((e) => e.isTls).length;
      tcp = all.where((e) => !e.isPairing && !e.isTls).length;
      return all;
    } catch (_) {
      failures++;
      return [];
    } finally {
      if (_epoch == epoch) _pending = null;
    }
  }
}
