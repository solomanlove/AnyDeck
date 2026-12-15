import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../adb/discovered_device.dart';
import '../hdc_service.dart';
import 'harmony_wireless_models.dart';

/// HDC 广播只报告数量，真正的候选由服务端放在 TCP Ready 列表中。
Iterable<String> harmonyReadyAddresses(String output) sync* {
  for (final line in const LineSplitter().convert(output)) {
    final fields = line.trim().split(RegExp(r'\s+'));
    if (fields.length < 3 || fields[1] != 'TCP' || fields[2] != 'Ready') {
      continue;
    }
    final address = normalizeHarmonyEndpoint(
      fields.first.replaceFirst(RegExp(r'^::ffff:', caseSensitive: false), ''),
    );
    if (address == null) continue;
    final octets = address.split(':').first.split('.').map(int.parse).toList();
    if (octets[0] == 10 ||
        (octets[0] == 192 && octets[1] == 168) ||
        (octets[0] == 172 && octets[1] >= 16 && octets[1] <= 31)) {
      yield address;
    }
  }
}

/// 主窗口串行处理 HDC 操作，每台设备独立退避，网络事件可以提前唤醒。
class HarmonyReconnect {
  HarmonyReconnect(
    this.service,
    this.snapshot,
    this.connect,
    this.rememberOnline,
  );

  final Future<void> Function(String address, String serial) rememberOnline;

  final HdcService Function() service;
  final HarmonyWirelessState Function() snapshot;
  final Future<bool> Function(String address, Set<String> identities, bool usb)
  connect;
  final _usbSerials = <String, String>{};
  final _prepared = <String>{};
  final _paused = <String>{};
  final _failures = <String, int>{};
  final _wait = <String, Timer>{};
  final _provisional = <String, String>{};
  Set<String> _usb = {};
  Set<String> online = {};
  Timer? _timer;
  Timer? _discoveryCooldown;
  bool _busy = false;
  bool _pending = false;
  bool _stopped = false;

  void devices(List<DiscoveredDevice> devices) {
    if (_stopped) return;
    final active = devices.where(
      (d) => d.isHarmony && d.isOnline && !d.isShared,
    );
    final usb = active
        .map((d) => d.id)
        .where(
          (id) =>
              !HdcServiceDeviceInfo.isNetworkId(id) &&
              DiscoveredDevice.hasUsableId(id) &&
              RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id) &&
              !id.startsWith('emulator-'),
        )
        .toSet();
    final tcp = active.map((d) => d.id).where((id) => id.contains(':')).toSet();
    if (setEquals(usb, _usb) && setEquals(tcp, online)) return;
    final added = usb.difference(_usb).isNotEmpty;
    _usb = usb;
    _usbSerials.removeWhere((key, id) {
      if (usb.contains(key)) return false;
      if (!_provisional.containsKey(id)) _prepared.remove(id);
      return true;
    });
    for (final address in online.difference(tcp)) {
      for (final item in snapshot().history.where(
        (e) => e.address == address,
      )) {
        if (item.deviceSerial != null) _reset(item.deviceSerial!);
      }
    }
    online = tcp;
    if (added) {
      recover();
    } else {
      schedule();
    }
  }

  void pause(String id) {
    _paused.add(id);
    _prepared.remove(id);
    _provisional.remove(id);
    _reset(id);
  }

  void resume(String id) {
    _paused.remove(id);
    _provisional.remove(id);
    _reset(id);
  }

  void _reset(String id) {
    _wait.remove(id)?.cancel();
    _failures.remove(id);
  }

  /// WLAN 地址变化时不必等待上一次离线退避结束。
  void ipChanged(String key) {
    if (!_usb.contains(key) || _stopped) return;
    _reset(_usbSerials[key] ?? key);
    schedule();
  }

  void recover({bool clearPaused = false}) {
    if (_stopped) return;
    if (clearPaused) _paused.clear();
    if (!snapshot().autoUsb || !snapshot().autoReconnect) {
      _provisional.clear();
      _prepared.clear();
    }
    for (final id in _wait.keys.toList()) {
      _reset(id);
    }
    _discoveryCooldown?.cancel();
    _timer?.cancel();
    schedule();
  }

  void schedule() {
    if (_stopped || !snapshot().autoReconnect) return;
    if (_busy) {
      _pending = true;
      return;
    }
    if (_timer?.isActive ?? false) return;
    _timer = Timer(const Duration(seconds: 1), _run);
  }

  bool allowed(String id, bool usb) {
    if (_stopped || _paused.contains(id)) return false;
    final state = snapshot();
    return state.autoReconnect &&
        (usb ? state.autoUsb : state.history.any((e) => e.deviceSerial == id));
  }

  void _delay(String id, bool success) {
    if (_stopped || _paused.contains(id) || !snapshot().autoReconnect) return;
    _wait.remove(id)?.cancel();
    final attempt = _failures[id] ?? 0;
    _failures[id] = success ? 0 : attempt + 1;
    final seconds = success
        ? 5
        : const [3, 10, 30, 60, 120][attempt.clamp(0, 4)];
    _wait[id] = Timer(Duration(seconds: seconds), () {
      _wait.remove(id);
      schedule();
    });
  }

  Future<void> _run() async {
    if (_stopped || !snapshot().autoReconnect) return;
    _busy = true;
    try {
      if (snapshot().connectingAddress != null) {
        _pending = true;
        return;
      }
      final history = <String, HarmonyWirelessEndpoint>{};
      for (final item in snapshot().history) {
        final id = item.deviceSerial;
        if (id != null && !_paused.contains(id)) {
          history.putIfAbsent(id, () => item);
        }
      }
      if (!snapshot().autoUsb) _provisional.clear();
      if (history.isEmpty && !snapshot().autoUsb) return;
      final hdc = service();
      final handled = <String>{};
      // 先读 USB 身份和实时 IP，避免打开端口导致 HDC 暂时重启后丢失目标。
      for (final key in _usb.toList()) {
        if (_stopped || !snapshot().autoReconnect) return;
        if (_wait.containsKey(key) || !_usb.contains(key)) continue;
        final id = _usbSerials[key] ?? await hdc.getDeviceSerial(key);
        if (_stopped || !_usb.contains(key)) continue;
        if (id == null) {
          _delay(key, false);
          continue;
        }
        _usbSerials[key] = id;
        final old = history[id];
        final enable = snapshot().autoUsb;
        if (!allowed(id, enable) || !handled.add(id) || _wait.containsKey(id)) {
          continue;
        }
        final ip = await hdc.getDeviceIp(key);
        if (!allowed(id, enable) || !_usb.contains(key)) continue;
        final address = normalizeHarmonyEndpoint('$ip:${old?.port ?? 5555}');
        if (address == null) {
          _delay(id, false);
          continue;
        }
        if (online.contains(address)) {
          if (old?.address != address &&
              await hdc.getDeviceSerial(address) == id &&
              allowed(id, enable)) {
            await rememberOnline(address, id);
          }
          continue;
        }
        if (enable &&
            !_prepared.contains(id) &&
            (old == null || (_failures[id] ?? 0) > 0)) {
          // 裸目标也可能是 UART，只有明确在线的 USB 设备可以自动改变监听模式。
          final targets = await hdc.run(['list', 'targets', '-v']);
          if (!allowed(id, true) || !_usb.contains(key)) continue;
          final usbConnected =
              targets.isSuccess &&
              const LineSplitter().convert(targets.stdout).any((line) {
                final fields = line.trim().split(RegExp(r'\s+'));
                return fields.length >= 3 &&
                    fields[0] == key &&
                    fields[1] == 'USB' &&
                    fields[2] == 'Connected';
              });
          if (!usbConnected) {
            _delay(id, false);
            continue;
          }
          final result = await hdc.enableTcpMode(key, port: old?.port ?? 5555);
          if (!allowed(id, true)) continue;
          if (!result.isSuccess) {
            _delay(id, false);
            continue;
          }
          _prepared.add(id);
        }
        if (enable && old == null) _provisional[id] = address;
        await _attempt(id, address, enable);
      }
      // tmode 可能暂时移除 USB 目标，保留已核验的地址直到首次 TCP 成功。
      for (final entry in _provisional.entries.toList()) {
        if (handled.add(entry.key) &&
            !_wait.containsKey(entry.key) &&
            allowed(entry.key, true)) {
          await _attempt(entry.key, entry.value, true);
        }
      }
      final missing = <String>{};
      for (final entry in history.entries) {
        final id = entry.key;
        if (handled.contains(id) ||
            _wait.containsKey(id) ||
            !allowed(id, false) ||
            online.contains(entry.value.address)) {
          continue;
        }
        if (!await _attempt(id, entry.value.address, false)) missing.add(id);
      }
      if (missing.any((id) => allowed(id, false)) &&
          !(_discoveryCooldown?.isActive ?? false)) {
        await _discover(hdc, missing);
      }
    } catch (error) {
      debugPrint('HarmonyOS reconnect: $error');
      if (!_stopped) _timer = Timer(const Duration(seconds: 30), _run);
    } finally {
      _busy = false;
      if (_pending) {
        _pending = false;
        schedule();
      }
    }
  }

  Future<bool> _attempt(String id, String address, bool usb) async {
    final success = await connect(address, {id}, usb);
    if (success ||
        (!_usbSerials.containsValue(id) && (_failures[id] ?? 0) >= 4)) {
      _provisional.remove(id);
    }
    _delay(id, success);
    return success;
  }

  Future<void> _discover(HdcService hdc, Set<String> missing) async {
    _discoveryCooldown = Timer(const Duration(minutes: 2), () {});
    final result = await hdc.run(['discover']);
    if (!result.isSuccess ||
        !missing.any((id) => allowed(id, false)) ||
        RegExp(r'total:\s*0\b').hasMatch(result.stdout)) {
      return;
    }
    final targets = await hdc.run(['list', 'targets', '-v']);
    if (_stopped || !targets.isSuccess) return;
    for (final address in harmonyReadyAddresses(
      targets.stdout,
    ).toSet().take(8)) {
      if (_stopped || missing.isEmpty) return;
      if (online.contains(address)) continue;
      final ids = snapshot().history
          .where(
            (e) =>
                missing.contains(e.deviceSerial) &&
                allowed(e.deviceSerial!, false) &&
                e.address != address &&
                address.endsWith(':${e.port}'),
          )
          .map((e) => e.deviceSerial!)
          .toSet();
      if (ids.isEmpty) continue;
      if (await connect(address, ids, false) && !_stopped) {
        missing.removeWhere(
          (id) => snapshot().history.any(
            (e) => e.deviceSerial == id && e.address == address,
          ),
        );
      }
    }
  }

  void stop() {
    _stopped = true;
    _timer?.cancel();
    _discoveryCooldown?.cancel();
    for (final timer in _wait.values) {
      timer.cancel();
    }
  }
}
