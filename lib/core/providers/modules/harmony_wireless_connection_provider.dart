import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../app/settings/app_settings_controller.dart';
import '../../adb/adb_result.dart';
import '../../adb/discovered_device.dart';
import '../../harmony/hdc_service_device_info.dart';
import '../../harmony/wireless/harmony_reconnect.dart';
import '../../harmony/wireless/harmony_wireless_models.dart';
import 'device_tracking_providers.dart';
import 'harmony_device_ip_provider.dart';
import 'service_providers.dart';

final harmonyWirelessConnectionProvider =
    NotifierProvider<HarmonyWirelessNotifier, HarmonyWirelessState>(
      HarmonyWirelessNotifier.new,
    );

/// 管理 HarmonyOS HDC 历史端点、身份绑定及按设备退避重连。
class HarmonyWirelessNotifier extends Notifier<HarmonyWirelessState> {
  static const _historyKey = 'harmony.wireless.history';
  static const _autoReconnectKey = 'harmony.wireless.autoReconnect';
  static const _maxHistory = 8;

  static const _autoUsbKey = 'harmony.wireless.autoUsb';
  late final HarmonyReconnect _controller;
  StreamSubscription<dynamic>? _events;
  bool _disposed = false;
  late Future<void> _loadFuture;

  @override
  HarmonyWirelessState build() {
    _controller = HarmonyReconnect(
      () => ref.read(hdcServiceProvider),
      () => state,
      (address, identities, usb) async {
        final result = await _connect(
          address,
          identities: identities,
          usb: usb,
        );
        return result.isSuccess;
      },
      _remember,
    );
    ref.onDispose(stop);
    if (ref.read(windowIdProvider).isNotEmpty) {
      _controller.stop();
      _loadFuture = Future.value();
      return const HarmonyWirelessState();
    }
    ref.listen(discoveredDevicesProvider, (_, next) {
      if (!_disposed && next.hasValue) _controller.devices(next.requireValue);
    });
    ref.listen(harmonyDeviceIpsProvider, (previous, next) {
      if (_disposed || !next.hasValue) return;
      for (final ip in next.requireValue.entries) {
        final old = previous?.value?[ip.key];
        if (old != null && old != ip.value) _controller.ipChanged(ip.key);
      }
    });
    _loadFuture = Future.microtask(_load);
    return const HarmonyWirelessState();
  }

  /// 仅 read 会使 Riverpod 在弹窗关闭时暂停上游设备流。由主窗口容器持有订阅直到销毁。
  static void attach(ProviderContainer container, Stream<dynamic> events) {
    if (container.read(windowIdProvider).isNotEmpty) return;
    container.listen(harmonyWirelessConnectionProvider.notifier, (_, notifier) {
      notifier._bindEvents(events);
    }, fireImmediately: true);
  }

  void _bindEvents(Stream<dynamic> events) {
    _events ??= events.listen(
      (_) => _controller.recover(),
      onError: (Object _) {},
    );
  }

  void stop() {
    _disposed = true;
    _controller.stop();
    unawaited(_events?.cancel());
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final rawHistory = prefs.getStringList(_historyKey) ?? const [];
    final history = <HarmonyWirelessEndpoint>[];
    for (final raw in rawHistory) {
      try {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        final address = normalizeHarmonyEndpoint(
          json['address'] as String? ?? '',
        );
        if (address == null) continue;
        final serial = json['deviceSerial'] as String? ?? '';
        history.add(
          HarmonyWirelessEndpoint(
            address: address,
            deviceSerial: DiscoveredDevice.hasUsableId(serial) ? serial : null,
            lastConnectedAt: DateTime.tryParse(
              json['lastConnectedAt'] as String? ?? '',
            ),
          ),
        );
      } catch (_) {
        // 忽略旧版本或损坏的单条历史记录。
      }
    }
    if (_disposed) return;
    state = state.copyWith(
      history: history,
      autoUsb: prefs.getBool(_autoUsbKey) ?? false,
      autoReconnect: prefs.getBool(_autoReconnectKey) ?? true,
    );
    _controller.devices(ref.read(discoveredDevicesProvider).value ?? const []);
    _controller.schedule();
  }

  Future<AdbResult> connect(
    String input, {
    bool remember = true,
    String? expectedSerial,
  }) async {
    await _loadFuture;
    return _connect(input, remember: remember, expectedSerial: expectedSerial);
  }

  Future<AdbResult> _connect(
    String input, {
    bool remember = true,
    String? expectedSerial,
    Set<String>? identities,
    bool usb = false,
  }) async {
    const cancelled = AdbResult(exitCode: 1, stdout: '', stderr: 'Cancelled');
    if (_disposed ||
        (identities != null &&
            !identities.any((id) => _controller.allowed(id, usb)))) {
      return cancelled;
    }
    final address = normalizeHarmonyEndpoint(input);
    if (address == null) {
      return const AdbResult(
        exitCode: 2,
        stdout: '',
        stderr: 'Invalid HarmonyOS IP:Port',
      );
    }
    if (state.connectingAddress != null) {
      return const AdbResult(
        exitCode: 1,
        stdout: '',
        stderr: 'Another HDC connection is in progress',
      );
    }
    state = state.copyWith(
      connectingAddress: address,
      clearError: true,
      messageKey: 'harmonyConnecting',
    );
    final hdc = ref.read(hdcServiceProvider);
    try {
      final result = await hdc.connectWireless(address);
      if (!result.isSuccess && !result.stdout.contains('Connect OK')) {
        if (!_disposed) {
          state = state.copyWith(
            error: result.message,
            messageKey: 'harmonyConnectFailed',
          );
        }
        return result;
      }
      final actual = await hdc.getDeviceSerial(address);
      // 自动任务必须在落盘前再次核对身份和授权，处理在途关闭、删除及断开。
      if (actual == null ||
          (expectedSerial != null && actual != expectedSerial) ||
          (identities != null && !identities.contains(actual))) {
        await hdc.disconnectWireless(address);
        final error = AdbResult(
          exitCode: 1,
          stdout: '',
          stderr: actual == null
              ? 'Unable to verify HarmonyOS device identity'
              : 'HarmonyOS device identity mismatch',
        );
        if (!_disposed) {
          state = state.copyWith(
            error: error.message,
            messageKey: actual == null
                ? 'wirelessIdentityUnknown'
                : 'wirelessIdentityMismatch',
          );
        }
        return error;
      }
      if (_disposed ||
          (identities != null && !_controller.allowed(actual, usb))) {
        await hdc.disconnectWireless(address);
        if (!_disposed) state = state.copyWith(clearMessage: true);
        return cancelled;
      }
      _controller.resume(actual);
      if (remember &&
          (identities == null ||
              !state.history.any(
                (e) => e.deviceSerial == actual && e.address == address,
              ))) {
        await _remember(address, actual);
      }
      if (!_disposed) {
        state = state.copyWith(messageKey: 'harmonyConnectSuccess');
      }
      return result;
    } catch (error) {
      if (!_disposed) {
        state = state.copyWith(
          error: error.toString(),
          messageKey: 'harmonyConnectFailed',
        );
      }
      return AdbResult(exitCode: 1, stdout: '', stderr: error.toString());
    } finally {
      if (!_disposed) state = state.copyWith(clearConnectingAddress: true);
    }
  }

  /// 用户关闭监听后，本次会话不再自动打开此设备的端口。
  Future<AdbResult> closeTcp(String key) async {
    final hdc = ref.read(hdcServiceProvider);
    final id = await hdc.getDeviceSerial(key);
    if (id != null) _controller.pause(id);
    return hdc.disableTcpMode(key);
  }

  Future<AdbResult> disconnect(String input) async {
    final address = normalizeHarmonyEndpoint(input);
    if (address == null) {
      return const AdbResult(
        exitCode: 2,
        stdout: '',
        stderr: 'Invalid HarmonyOS IP:Port',
      );
    }
    final endpoint = state.history
        .where((item) => item.address == address)
        .firstOrNull;
    _controller.pause(endpoint?.deviceSerial ?? address);
    return ref.read(hdcServiceProvider).disconnectWireless(address);
  }

  Future<void> removeHistory(String address) async {
    for (final entry in state.history.where((e) => e.address == address)) {
      _controller.pause(entry.deviceSerial ?? address);
    }
    if (_controller.online.contains(address)) {
      await disconnect(address);
    }
    final next = state.history
        .where((item) => item.address != address)
        .toList();
    state = state.copyWith(history: next);
    await _saveHistory(next);
  }

  Future<void> setAutoReconnect(bool value) async {
    await _loadFuture;
    if (_disposed) return;
    state = state.copyWith(autoReconnect: value);
    _controller.recover(clearPaused: value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoReconnectKey, value);
  }

  Future<void> setAutoUsb(bool value) async {
    await _loadFuture;
    if (_disposed) return;
    state = state.copyWith(autoUsb: value);
    _controller.recover();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoUsbKey, value);
  }

  Future<void> _remember(String address, String? deviceSerial) async {
    final next = [
      HarmonyWirelessEndpoint(
        address: address,
        deviceSerial: deviceSerial,
        lastConnectedAt: DateTime.now(),
      ),
      ...state.history.where(
        (item) => item.address != address && item.deviceSerial != deviceSerial,
      ),
    ].take(_maxHistory).toList();
    state = state.copyWith(history: next);
    await _saveHistory(next);
  }

  Future<void> _saveHistory(List<HarmonyWirelessEndpoint> history) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _historyKey,
      history
          .map(
            (item) => jsonEncode({
              'address': item.address,
              'deviceSerial': item.deviceSerial,
              'lastConnectedAt': item.lastConnectedAt?.toIso8601String(),
            }),
          )
          .toList(),
    );
  }
}
