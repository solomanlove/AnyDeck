import 'dart:async';

import '../../app/settings/app_settings.dart';
import '../device_groups/device_group.dart';
import '../providers/modules/registered_device_model.dart';
import 'mac_notification_bridge.dart';

/// 只在同一平台内按物理序列号合并通道，避免同名设备互相抑制通知。
typedef _ConnectionKey = ({DeviceGroupPlatform platform, String serial});

/// 按设备平台筛选连接提醒，并对上下线防抖。
class DeviceConnectionNotificationService {
  DeviceConnectionNotificationService({
    required this.bridge,
    required this.settingsGetter,
    required this.bodyTextResolver,
    this.settingsLoaded,
    this.connectDebounce = const Duration(seconds: 2),
    this.disconnectDebounce = const Duration(seconds: 2),
  });

  final MacNotificationBridge bridge;
  final AppSettings Function() settingsGetter;
  final Future<void>? settingsLoaded;
  final String Function() bodyTextResolver;
  final Duration connectDebounce;
  final Duration disconnectDebounce;

  // 按 UDID 冷却，USB 与双通道不参与。到期自动释放，不补发通知。
  final _wifiCooldowns = <String, Timer>{};
  final _pendingDevices = <_ConnectionKey, RegisteredDevice>{};
  bool _disposed = false;
  final _handled = <_ConnectionKey, Object>{};
  final _connectTimers = <_ConnectionKey, Timer>{};
  final _disconnectTimers = <_ConnectionKey, Timer>{};

  /// 当设备列表或状态更新时调用。
  void onDevicesUpdated(List<RegisteredDevice> devices) {
    final onlineDevices = <_ConnectionKey, RegisteredDevice>{};

    for (final d in devices) {
      if (d.isOnline && d.status == 'device') {
        final key = (
          platform: DeviceGroupPlatform.of(d),
          serial: d.serial?.isNotEmpty == true ? d.serial! : d.id,
        );
        onlineDevices.putIfAbsent(key, () => d);
      }
    }

    // 1. 处理上线事件（2 秒防抖）
    for (final entry in onlineDevices.entries) {
      final key = entry.key;
      _disconnectTimers.remove(key)?.cancel();
      if (_handled.containsKey(key)) continue;

      // 防抖期间可能切换 USB，按最后一次上报的通道判断。
      _pendingDevices[key] = entry.value;
      if (_connectTimers.containsKey(key)) continue;
      _connectTimers[key] = Timer(connectDebounce, () async {
        _connectTimers.remove(key);
        final device = _pendingDevices.remove(key)!;
        // 关闭通知的平台也消费本次上线，避免打开设置后补发历史连接。
        final connection = Object();
        _handled[key] = connection;
        final wifiOnly =
            device.hasIosNetworkConnection && !device.hasUsbConnection;
        if (wifiOnly && _wifiCooldowns.containsKey(device.id)) return;

        // 等待初始设置及系统授权时可能断线重连，只允许本次连接发送。
        await settingsLoaded;
        bool enabled() =>
            !_disposed &&
            identical(_handled[key], connection) &&
            !_disconnectTimers.containsKey(key) &&
            settingsGetter().connectionNotificationPlatforms.contains(
              key.platform,
            );
        if (!enabled()) return;
        final body = bodyTextResolver();

        var authorization = await bridge.getAuthorizationStatus();
        if (authorization == 'notDetermined') {
          if (!enabled()) return;
          final granted = await bridge.requestAuthorization();
          authorization = granted ? 'authorized' : 'denied';
        }
        if (authorization != 'authorized' && authorization != 'provisional') {
          return;
        }

        if (!enabled()) return;
        final sent = await bridge.showNotification(
          id: 'conn_${key.platform.name}_${key.serial}',
          title: device.displayName,
          body: body,
          payload: {
            'type': 'device_connected',
            'deviceId': device.id,
            'deviceSerial': key.serial,
            'targetTab': 0,
          },
        );
        if (_disposed) return;
        if (sent && wifiOnly) {
          _wifiCooldowns[device.id] = Timer(const Duration(minutes: 5), () {
            _wifiCooldowns.remove(device.id);
          });
        }
      });
    }

    // 2. 处理离线事件（防抖后重置已通知状态）
    final currentOnlineKeys = onlineDevices.keys.toSet();
    final disconnectedKeys = _handled.keys.where(
      (key) => !currentOnlineKeys.contains(key),
    );

    for (final key in disconnectedKeys) {
      if (_disconnectTimers.containsKey(key)) continue;

      _disconnectTimers[key] = Timer(disconnectDebounce, () {
        _disconnectTimers.remove(key);
        _handled.remove(key);
      });
    }

    // 清理未完成但已离线的上线 Timer
    final pendingKeys = _connectTimers.keys.toList();
    for (final key in pendingKeys) {
      if (!currentOnlineKeys.contains(key)) {
        _connectTimers.remove(key)?.cancel();
        _pendingDevices.remove(key);
      }
    }
  }

  void dispose() {
    _disposed = true;
    _pendingDevices.clear();
    for (final timer in _wifiCooldowns.values) {
      timer.cancel();
    }
    _wifiCooldowns.clear();
    for (final t in _connectTimers.values) {
      t.cancel();
    }
    _connectTimers.clear();
    for (final t in _disconnectTimers.values) {
      t.cancel();
    }
    _disconnectTimers.clear();
    _handled.clear();
  }
}
