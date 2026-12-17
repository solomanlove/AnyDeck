import 'dart:async';
import '../../app/settings/app_settings.dart';
import '../providers/modules/registered_device_model.dart';
import 'mac_notification_bridge.dart';

/// 三个平台共用连接通知，按物理序列号合并通道并对上下线防抖。
class DeviceConnectionNotificationService {
  DeviceConnectionNotificationService({
    required this.bridge,
    required this.settingsGetter,
    required this.bodyTextResolver,
    this.connectDebounce = const Duration(seconds: 2),
    this.disconnectDebounce = const Duration(seconds: 2),
  });

  final MacNotificationBridge bridge;
  final AppSettings Function() settingsGetter;
  final String Function() bodyTextResolver;
  final Duration connectDebounce;
  final Duration disconnectDebounce;

  final Set<String> _notifiedSerials = {};
  final Map<String, Timer> _connectTimers = {};
  final Map<String, Timer> _disconnectTimers = {};

  /// 当设备列表或状态更新时调用。
  void onDevicesUpdated(List<RegisteredDevice> devices) {
    final onlineDevices = <String, RegisteredDevice>{};

    for (final d in devices) {
      if (d.isOnline && d.status == 'device') {
        final key = d.serial?.isNotEmpty == true ? d.serial! : d.id;
        // 没有硬件序列号时沿用注册表 ID（如 iOS UDID）。
        onlineDevices.putIfAbsent(key, () => d);
      }
    }

    // 1. 处理上线事件（2 秒防抖）
    for (final entry in onlineDevices.entries) {
      final serial = entry.key;
      final device = entry.value;

      // 如果正在等待断线确认，取消断线计时
      _disconnectTimers.remove(serial)?.cancel();

      if (_notifiedSerials.contains(serial)) {
        // 已通知过，跳过
        continue;
      }

      if (_connectTimers.containsKey(serial)) {
        // 已经在 2 秒防抖倒计时中
        continue;
      }

      // 启动连接防抖
      _connectTimers[serial] = Timer(connectDebounce, () async {
        _connectTimers.remove(serial);
        final settings = settingsGetter();
        if (!settings.deviceConnectNotification) {
          _notifiedSerials.add(serial);
          return;
        }

        final body = bodyTextResolver();

        var authorization = await bridge.getAuthorizationStatus();
        if (authorization == 'notDetermined') {
          final granted = await bridge.requestAuthorization();
          authorization = granted ? 'authorized' : 'denied';
        }
        if (authorization != 'authorized' && authorization != 'provisional') {
          _notifiedSerials.add(serial);
          return;
        }

        await bridge.showNotification(
          id: 'conn_$serial',
          title: device.displayName,
          body: body,
          payload: {
            'type': 'device_connected',
            'deviceId': device.id,
            'deviceSerial': serial,
            'targetTab': 0,
          },
        );
        _notifiedSerials.add(serial);
      });
    }

    // 2. 处理离线事件（防抖后重置已通知状态）
    final currentOnlineKeys = onlineDevices.keys.toSet();
    final disconnectedKeys = _notifiedSerials.difference(currentOnlineKeys);

    for (final serial in disconnectedKeys) {
      if (_disconnectTimers.containsKey(serial)) continue;

      _disconnectTimers[serial] = Timer(disconnectDebounce, () {
        _disconnectTimers.remove(serial);
        _notifiedSerials.remove(serial);
      });
    }

    // 清理未完成但已离线的上线 Timer
    final pendingKeys = _connectTimers.keys.toList();
    for (final key in pendingKeys) {
      if (!currentOnlineKeys.contains(key)) {
        _connectTimers.remove(key)?.cancel();
      }
    }
  }

  void dispose() {
    for (final t in _connectTimers.values) {
      t.cancel();
    }
    _connectTimers.clear();
    for (final t in _disconnectTimers.values) {
      t.cancel();
    }
    _disconnectTimers.clear();
    _notifiedSerials.clear();
  }
}
