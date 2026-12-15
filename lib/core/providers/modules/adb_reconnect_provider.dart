import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../app/settings/app_settings_controller.dart';
import '../../adb/discovered_device.dart';
import '../../adb/wireless/adb_mdns_discovery.dart';
import 'adb_wireless_connection_provider.dart';
import 'device_registry_providers.dart';
import 'device_tracking_providers.dart';
import 'registered_device_model.dart';
import 'service_providers.dart';

/// 仅稳定的 Android 实体设备身份可保存为重连目标，禁止以 IP 替代。
String? reconnectIdentity(RegisteredDevice device) {
  final id = device.serial ?? device.id;
  if (device.isIos ||
      device.isHarmony ||
      device.isShared ||
      device.isEmulator ||
      device.id.startsWith('airplay-') ||
      !isPhysicalUsbId(id) ||
      !DiscoveredDevice.hasUsableId(id)) {
    return null;
  }
  return id;
}

final adbReconnectProvider =
    NotifierProvider<AdbReconnectController, Set<String>>(
      AdbReconnectController.new,
    );

/// 每台设备各自退避。主动断开、移除和关闭开关均撤销授权及在途重试。
class AdbReconnectController extends Notifier<Set<String>> {
  static const _key = 'adb.wireless.reconnect.serials';
  static const _delays = [2, 5, 10, 30, 60];
  final _timers = <String, Timer>{};
  final _tries = <String, int>{};
  final _running = <String>{};
  final _generation = <String, int>{};
  final _stale = <String>{};
  final _touched = <String>{};
  ProviderSubscription<List<RegisteredDevice>>? _registrySubscription;
  List<RegisteredDevice> _devices = [];
  Timer? _debounce;
  bool _networkChanged = false;
  bool _stopped = false;
  late Future<SharedPreferences> _prefs;
  int attempts = 0;
  int successes = 0;
  int networkEvents = 0;
  int get pending => _timers.length + _running.length;

  @override
  Set<String> build() {
    if (ref.read(windowIdProvider).isNotEmpty) return {};
    ref.onDispose(stop);
    _prefs = SharedPreferences.getInstance();
    unawaited(_restore());
    // 注册表在断开和删除时会撤销重连授权。由主窗口容器独立订阅快照，
    // 避免两个 Provider 相互依赖，订阅随 stop 一起释放。
    final registry = ref.container.listen(deviceRegistryProvider, (_, devices) {
      _devices = devices;
      _sync();
    });
    _registrySubscription = registry;
    _devices = registry.read();
    return {};
  }

  StreamSubscription<dynamic>? _events;

  /// 仅桌面主窗口注册，避免独立引擎重复订阅系统网络事件。
  void bindEvents(Stream<dynamic> events) {
    _events ??= events.listen((reason) {
      if (_stopped) return;
      _debounce?.cancel();
      _networkChanged |= reason != 'wake';
      _debounce = Timer(const Duration(seconds: 1), () {
        recover(networkChanged: _networkChanged);
        _networkChanged = false;
      });
    }, onError: (Object error) => debugPrint('ADB network: $error'));
  }

  Future<void> _restore() async {
    try {
      final saved = (await _prefs).getStringList(_key) ?? [];
      if (_stopped) return;
      state = {...state, ...saved.where((id) => !_touched.contains(id))};
      _sync();
    } catch (e) {
      debugPrint('ADB reconnect preferences: $e');
    }
  }

  Future<void> setEnabled(String serial, bool enabled) async {
    if (_stopped || ref.read(windowIdProvider).isNotEmpty) return;
    if (enabled &&
        (!isPhysicalUsbId(serial) || !DiscoveredDevice.hasUsableId(serial))) {
      return;
    }
    _touched.add(serial);
    _reset(serial);
    state = enabled ? {...state, serial} : ({...state}..remove(serial));
    _sync();
    final prefs = await _prefs;
    if (!_stopped) await prefs.setStringList(_key, state.toList());
  }

  void _reset(String id) {
    _timers.remove(id)?.cancel();
    _tries.remove(id);
    _generation[id] = (_generation[id] ?? 0) + 1;
  }

  RegisteredDevice? _target(String id) =>
      _devices.where((d) => reconnectIdentity(d) == id).firstOrNull;

  bool _connected(RegisteredDevice d) =>
      d.isOnline && (d.hasTcpConnection || d.hasWifiDebuggingConnection);

  void _sync() {
    if (_stopped) return;
    for (final id in state) {
      final device = _target(id);
      if (device == null || _connected(device)) {
        if (device != null) _stale.remove(id);
        _timers.remove(id)?.cancel();
        _tries.remove(id);
        continue;
      }
      final n = _tries[id] ?? 0;
      if (_running.contains(id) ||
          _timers.containsKey(id) ||
          n >= _delays.length) {
        continue;
      }
      _timers[id] = Timer(Duration(seconds: _delays[n]), () => _retry(id));
    }
  }

  Future<void> _retry(String id) async {
    _timers.remove(id);
    final device = _target(id);
    if (_stopped ||
        device == null ||
        _connected(device) ||
        !state.contains(id)) {
      return;
    }
    final epoch = _generation[id];
    bool wanted() =>
        !_stopped && _generation[id] == epoch && state.contains(id);
    _running.add(id);
    _tries[id] = (_tries[id] ?? 0) + 1;
    attempts++;
    try {
      final result = await ref
          .read(adbWirelessConnectionProvider.notifier)
          .reconnect(id, _stale.contains(id) ? null : device.wifiIp, wanted);
      if (wanted() && result.isSuccess) successes++;
    } finally {
      _running.remove(id);
      _sync();
    }
  }

  /// 网络重建后废弃旧地址，不以旧网段的 IP 猜测设备。
  void recover({bool networkChanged = true}) {
    if (_stopped) return;
    networkEvents++;
    AdbMdnsDiscovery(ref.read(adbServiceProvider)).invalidate();
    ref.read(adbWirelessConnectionProvider.notifier).invalidateAddresses();
    if (ref.read(deviceDiscoveryTrackerProvider.exists)) {
      ref.read(deviceDiscoveryTrackerProvider).recover();
    }
    for (final id in state) {
      _reset(id);
      if (networkChanged) _stale.add(id);
    }
    _sync();
  }

  void stop() {
    if (_stopped) return;
    _stopped = true;
    _registrySubscription?.close();
    _registrySubscription = null;
    unawaited(_events?.cancel());
    _debounce?.cancel();
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
  }
}
