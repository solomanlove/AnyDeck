import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dbus/dbus.dart';

/// 通过当前桌面的通知服务发送消息。仅在进程中保留点击参数，避免写入系统通知。
class LinuxNotifications {
  LinuxNotifications(this.onClick, {this._client});

  static const _name = 'org.freedesktop.Notifications';
  // 打开主窗口不依赖 D-Bus。第一次请求通知时才解析会话地址。
  DBusClient? _client;
  final void Function(Map<String, dynamic>) onClick;
  late final _service = DBusRemoteObject(
    _client ??= DBusClient.session(),
    name: _name,
    path: DBusObjectPath('/org/freedesktop/Notifications'),
  );
  final _subscriptions = <StreamSubscription<DBusSignal>>[];
  final _entries = <String, ({int key, Map<String, dynamic> payload})>{};
  bool _disposed = false;

  Future<DBusMethodSuccessResponse> _call(
    String method,
    List<DBusValue> args,
    String signature,
  ) => _service
      .callMethod(_name, method, args, replySignature: DBusSignature(signature))
      .timeout(const Duration(seconds: 4));

  Future<Set<String>> _capabilities() async {
    final reply = await _call('GetCapabilities', [], 'as');
    return reply.returnValues.single.asStringArray().toSet();
  }

  /// Linux 没有统一的单应用授权查询接口，按当前会话服务是否可用判断。
  Future<bool> available() async {
    try {
      await _capabilities();
      return true;
    } catch (_) {
      return false;
    }
  }

  void _observe() {
    if (_subscriptions.isNotEmpty || _disposed) return;
    for (final name in ['ActionInvoked', 'NotificationClosed']) {
      final actions = name == 'ActionInvoked';
      final signals = DBusRemoteObjectSignalStream(
        object: _service,
        interface: _name,
        name: name,
        signature: DBusSignature(actions ? 'us' : 'uu'),
      );
      _subscriptions.add(
        signals.listen((signal) {
          final key = signal.values.first.asUint32();
          final match = _entries.entries
              .where((e) => e.value.key == key)
              .firstOrNull;
          if (_disposed || match == null) return;
          if (!actions) {
            _entries.remove(match.key);
            return;
          }
          final action = signal.values.last.asString();
          if (!const {'default', 'accept', 'reject'}.contains(action)) return;
          onClick({
            ...match.value.payload,
            'notificationId': match.key,
            'notificationAction': action == 'default' ? 'open' : action,
          });
        }, onError: (Object _) {}),
      );
    }
  }

  /// 不支持操作按钮时，来件交由原有应用内对话框处理。
  Future<bool> show({
    required String id,
    required String title,
    required String body,
    String subtitle = '',
    String? iconPath,
    Map<String, dynamic>? payload,
    String? accept,
    String? reject,
  }) async {
    final capabilities = await _capabilities();
    final actions = capabilities.contains('actions');
    if (_disposed || (accept != null && !actions)) return false;
    _observe();
    final text = [subtitle, body].where((s) => s.isNotEmpty).join('\n');
    final reply = await _call('Notify', [
      const DBusString('AnyDeck'),
      DBusUint32(_entries[id]?.key ?? 0),
      DBusString(iconPath == null || iconPath.isEmpty ? 'anydeck' : iconPath),
      DBusString(title),
      DBusString(
        capabilities.contains('body-markup')
            ? const HtmlEscape().convert(text)
            : text,
      ),
      DBusArray.string([
        if (actions) ...['default', 'AnyDeck'],
        if (accept != null && reject != null) ...[
          'accept',
          accept,
          'reject',
          reject,
        ],
      ]),
      DBusDict.stringVariant({'desktop-entry': const DBusString('anydeck')}),
      const DBusInt32(-1),
    ], 'u');
    final key = reply.returnValues.single.asUint32();
    if (_disposed || key == 0) return false;
    _entries[id] = (key: key, payload: {...?payload});
    return true;
  }

  /// 只能移除本实例发出的通知，按业务 ID 过滤，避免影响其他应用。
  Future<void> removeWhere(bool Function(String) matches) async {
    for (final id in _entries.keys.where(matches).toList()) {
      final entry = _entries.remove(id);
      if (entry != null) {
        await _call('CloseNotification', [DBusUint32(entry.key)], '');
      }
    }
  }

  Future<void> openSettings() async {
    final kde =
        Platform.environment['XDG_CURRENT_DESKTOP']?.contains('KDE') ?? false;
    await Process.start(kde ? 'systemsettings' : 'gnome-control-center', [
      kde ? 'kcm_notifications' : 'notifications',
    ], mode: ProcessStartMode.detached);
  }

  Future<void> dispose() async {
    _disposed = true;
    _entries.clear();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _client?.close();
  }
}
