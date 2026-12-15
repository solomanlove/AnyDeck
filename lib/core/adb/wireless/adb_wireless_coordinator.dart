import 'dart:async';

import '../discovered_device.dart';
import '../adb_service.dart';
import 'adb_wireless_probe.dart';
import 'adb_wireless_state.dart';

/// 主窗口无线连接编排：USB 只读探测、TLS 优先、传统 TCP 兼容。
/// 同设备合并请求，所有设备任务串行执行，避免重启风暴和并发 ADB 进程。
class AdbWirelessCoordinator {
  AdbWirelessCoordinator(
    AdbService adb, {
    required this.onState,
    this.restartDelay = const Duration(seconds: 2),
    this.readyTimeout = const Duration(seconds: 10),
    this.pollDelay = const Duration(milliseconds: 500),
    this.detachGrace = const Duration(seconds: 15),
  }) {
    probe = AdbWirelessProbe(adb, isCancelled: () => _disposed);
  }

  final void Function(AdbWirelessState) onState;
  final Duration restartDelay;
  final Duration readyTimeout;
  final Duration pollDelay;
  final Duration detachGrace;
  late final AdbWirelessProbe probe;
  final _jobs = <String, Future<AdbWirelessResult>>{};
  final _preparations = <String, Future<AdbWirelessResult>>{};
  final _seenUsb = <String>{};
  Set<String> _onlineUsb = {};
  final _detachTimers = <String, Timer>{};
  final _ips = <String, String>{};
  final _serials = <String, String>{};
  Future<void> _tail = Future.value();
  bool _disposed = false;

  /// 仅处理已授权的 Android 实体 USB；短暂重启离线不清除本次准备标记。
  void observe(List<DiscoveredDevice> devices) {
    if (_disposed) return;
    final usb = devices.where(
      (d) => d.isOnline && !d.isIos && !d.isHarmony && isPhysicalUsbId(d.id),
    );
    final onlineIds = usb.map((d) => d.id).toSet();
    _onlineUsb = onlineIds;
    for (final id in _seenUsb.difference(onlineIds)) {
      _detachTimers.putIfAbsent(
        id,
        () => Timer(detachGrace, () {
          _detachTimers.remove(id);
          if (!_jobs.containsKey(id)) _seenUsb.remove(id);
        }),
      );
    }
    for (final device in usb) {
      _detachTimers.remove(device.id)?.cancel();
      if (_seenUsb.add(device.id)) unawaited(prepareWirelessOverUsb(device.id));
    }
  }

  void _emit(
    String key,
    String message, {
    bool busy = false,
    bool failed = false,
  }) {
    if (_disposed) return;
    onState(
      AdbWirelessState(
        deviceId: key,
        messageKey: message,
        busy: busy,
        failed: failed,
        ip: _ips[key],
        serial: _serials[key],
      ),
    );
  }

  Future<AdbWirelessResult> _schedule(
    String key,
    Future<AdbWirelessResult> Function() action,
  ) {
    if (_disposed) {
      return Future.value(const AdbWirelessResult('wirelessCancelled'));
    }
    final current = _jobs[key];
    if (current != null) return current;
    _emit(key, 'wirelessPreparing', busy: true);
    final job = _tail.then((_) async {
      if (_disposed) return const AdbWirelessResult('wirelessCancelled');
      try {
        return await action();
      } catch (error) {
        return AdbWirelessResult('wirelessFailed', detail: error.toString());
      }
    });
    _jobs[key] = job;
    _tail = job.then((result) {
      _jobs.remove(key);
      if (!_onlineUsb.contains(key) && !_detachTimers.containsKey(key)) {
        _seenUsb.remove(key);
      }
      _emit(key, result.messageKey, failed: !result.isSuccess);
    });
    return job;
  }

  Future<AdbWirelessResult> prepareWirelessOverUsb(String id) {
    _seenUsb.add(id);
    final existing = _preparations[id];
    if (existing != null) return existing;
    final job = _schedule(id, () => _prepareWirelessOverUsb(id));
    _preparations[id] = job;
    unawaited(job.then((_) => _preparations.remove(id)));
    return job;
  }

  /// 元数据探测复用 USB 身份和地址读取的完成时机。
  Future<void> waitForPreparation(String id) async {
    await _preparations[id];
  }

  /// 接收其他设备信息探针取得的最新地址，供后续无线连接直接复用。
  void rememberIp(String id, String ip) {
    if (_disposed || wirelessIpv4(ip) == null) return;
    _ips[id] = ip;
  }

  Future<AdbWirelessResult> _prepareWirelessOverUsb(String id) async {
    _ips.remove(id);
    _serials.remove(id);
    if (!await probe.online(id)) {
      return const AdbWirelessResult('wirelessAuthorize');
    }
    final identity = await probe.serial(id);
    if (identity == null) return const AdbWirelessResult('wirelessIdentityUnknown');
    _serials[id] = identity;
    // 插线只查一次地址，避免没有 Wi-Fi 的设备阻塞其他设备的操作。
    final ip = await probe.ip(id);
    if (ip != null) {
      _ips[id] = ip;
      return const AdbWirelessResult('wirelessReady', success: true);
    }
    return const AdbWirelessResult('wirelessNoIp');
  }

  /// 已监听 5555 时跳过重启，避免插线或重新点击打断现有会话。
  Future<bool> _enable(String source) async {
    final port = await probe.run([
      '-s',
      source,
      'shell',
      'getprop',
      'service.adb.tcp.port',
    ]);
    if (port.isSuccess && port.stdout.trim() == '5555') return true;
    final result = await probe.run(['-s', source, 'tcpip', '5555']);
    if (!result.isSuccess) return false;
    await Future<void>.delayed(restartDelay);
    final watch = Stopwatch()..start();
    while (!_disposed && watch.elapsed < readyTimeout) {
      if (await probe.online(source, timeout: _remaining(watch))) return true;
      await Future<void>.delayed(pollDelay);
    }
    return false;
  }

  Duration _remaining(Stopwatch watch) {
    final remaining = readyTimeout - watch.elapsed;
    if (remaining <= Duration.zero) return Duration.zero;
    return remaining < const Duration(seconds: 2)
        ? remaining
        : const Duration(seconds: 2);
  }

  /// 点击连接时只使用目标设备身份；source 可为当前 USB/TLS 通道。
  Future<AdbWirelessResult> connect({
    required String key,
    String? serial,
    String? source,
    String? ip,
    List<String> connections = const [],
    bool Function()? stillWanted,
  }) async {
    // 等待自动准备完成后再连接，同期点击合并为一个连接任务。
    final preparing = _preparations[source ?? key];
    if (preparing != null) await preparing;
    return _schedule(key, () => _connect(key, serial, source, ip, connections, stillWanted));
  }

  Future<AdbWirelessResult> _connect(
    String key,
    String? serial,
    String? source,
    String? ip,
    List<String> connections,
    bool Function()? stillWanted,
  ) async {
    bool cancelled() => _disposed || !(stillWanted?.call() ?? true);
    if (cancelled()) return const AdbWirelessResult('wirelessCancelled');
    serial ??= _serials[source] ?? _serials[key];
    ip = wirelessIpv4(ip) ?? (stillWanted == null ? _ips[source] ?? _ips[key] : null);
    String? usb;
    if (source != null && await probe.online(source)) {
      final actual = await probe.serial(source);
      final alias = serial == source && isPhysicalUsbId(source) &&
          (_serials[source] == null || _serials[source] == actual);
      if (actual == null || (serial != null && actual != serial && !alias)) {
        return const AdbWirelessResult('wirelessIdentityMismatch');
      }
      serial = actual;
      if (isPhysicalUsbId(source)) {
        usb = source;
        ip = await probe.ip(source);
      } else {
        ip = await probe.ip(source) ?? ip;
      }
    }
    if (serial == null || !DiscoveredDevice.hasUsableId(serial)) {
      return const AdbWirelessResult('wirelessIdentityUnknown');
    }
    _serials[key] = serial;
    if (ip != null) _ips[key] = ip;
    const tls = AdbWirelessResult('wirelessTlsConnected', success: true);
    const tcp = AdbWirelessResult('wirelessConnected', success: true);
    // 复用已在线且身份匹配的 TLS，绝不为切换端口重启它。
    for (final id in {...connections, ?source}.where(isWirelessTlsId)) {
      if (cancelled()) return const AdbWirelessResult('wirelessCancelled');
      if (await probe.online(id) && await probe.serial(id) == serial) {
        final activeIp = await probe.ip(id) ?? ip;
        if (activeIp != null) _ips[key] = activeIp;
        return tls;
      }
    }
    final attempts = stillWanted == null ? 3 : 1;
    for (var i = 0; i < attempts && !cancelled(); i++) {
      _emit(key, 'wirelessDiscovering', busy: true);
      final endpoints = (await probe.discover())
          .where((e) => e.matches(serial, ip)).toList()
        ..sort((a, b) => (b.isTls ? 1 : 0).compareTo(a.isTls ? 1 : 0));
      final tried = <String>{};
      _emit(key, 'wirelessConnecting', busy: true);
      for (final endpoint in endpoints) {
        if (cancelled()) return const AdbWirelessResult('wirelessCancelled');
        if (!tried.add(endpoint.address)) continue;
        if (await probe.connect(endpoint.address, serial, stillWanted: stillWanted)) {
          _ips[key] = endpoint.ip;
          return endpoint.isTls ? tls : tcp;
        }
      }
      if (cancelled()) return const AdbWirelessResult('wirelessCancelled');
      if (i == 0 && ip != null) {
        // 仅用户主动点击且 USB 身份仍一致时允许开启传统端口。
        if (usb != null && stillWanted == null) {
          if (await probe.serial(usb) != serial) {
            return const AdbWirelessResult('wirelessIdentityMismatch');
          }
          if (!await _enable(usb)) return const AdbWirelessResult('wirelessEnableFailed');
          if (await probe.serial(usb) != serial) {
            return const AdbWirelessResult('wirelessIdentityMismatch');
          }
          ip = await probe.ip(usb) ?? ip;
          tried.remove('$ip:5555');
        }
        if (tried.add('$ip:5555') &&
            await probe.connect('$ip:5555', serial, stillWanted: stillWanted)) {
          _ips[key] = ip;
          return tcp;
        }
      }
      if (i + 1 < attempts) await Future<void>.delayed(const Duration(seconds: 1));
    }
    return const AdbWirelessResult('wirelessUnavailable');
  }

  void invalidateAddresses() => _ips.clear();

  /// 配对后使用发现的 TLS 连接端口，绝不把配对端口当作连接端口。
  Future<AdbWirelessResult> pairAndConnect(String address, String code) => _schedule(
    'pair:$address',
    () async {
      final result = await probe.run([
        'pair',
        address,
        code,
      ], timeout: const Duration(seconds: 15));
      final ip = wirelessIpv4(address.split(':').first);
      if (!result.isSuccess ||
          !result.stdout.contains('Successfully paired') ||
          ip == null) {
        return AdbWirelessResult('wirelessPairFailed', detail: result.message);
      }
      // 新版 adb 会返回配对 GUID，同 IP 下也只使用对应服务实例。
      final guid = RegExp(r'\[guid=([^\]]+)\]').firstMatch(result.stdout)?.group(1);
      for (var i = 0; i < 5 && !_disposed; i++) {
        for (final endpoint in await probe.discover()) {
          if (!endpoint.isTls || endpoint.ip != ip || endpoint.address == address) {
            continue;
          }
          if (guid != null && endpoint.name != guid &&
              !endpoint.name.startsWith('$guid (')) {
            continue;
          }
          if (!await probe.connect(endpoint.address, null)) continue;
          final serial = await probe.serial(endpoint.address);
          if (serial == null) continue;
          _ips[serial] = ip;
          _serials[serial] = serial;
          _emit(serial, 'wirelessTlsConnected');
          return const AdbWirelessResult('wirelessTlsConnected', success: true);
        }
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      return const AdbWirelessResult('wirelessPairedNoService');
    },
  );

  void dispose() {
    _disposed = true;
    for (final timer in _detachTimers.values) {
      timer.cancel();
    }
    _detachTimers.clear();
  }
}
