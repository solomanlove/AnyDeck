import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'linux_notifications.dart';

/// 桌面通知通道，接入 macOS 通知中心、Windows Toast 和 Linux 会话总线。
class MacNotificationBridge {
  MacNotificationBridge({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('any_deck/notifications') {
    // 仅真实 Linux 宿主可访问会话总线，界面平台覆盖不改变系统能力。
    if (!kIsWeb && Platform.isLinux && defaultTargetPlatform == TargetPlatform.linux) {
      _linux = LinuxNotifications(_clickStreamController.add);
    } else {
      _channel.setMethodCallHandler(_handleMethodCall);
    }
  }

  LinuxNotifications? _linux;

  bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.windows || _linux != null);

  final MethodChannel _channel;
  final _clickStreamController =
      StreamController<Map<String, dynamic>>.broadcast();

  /// 通知点击事件流，包含 deviceId、targetTab、messageId 等 payload。
  Stream<Map<String, dynamic>> get clickStream => _clickStreamController.stream;

  Future<dynamic> _handleMethodCall(MethodCall call) async {
    if (call.method == 'onNotificationClicked') {
      final args = call.arguments;
      if (args is Map) {
        _clickStreamController.add(Map<String, dynamic>.from(args));
      }
    }
    return null;
  }

  /// 请求系统本地通知权限（alert, sound, badge）。
  Future<bool> requestAuthorization() async {
    try {
      return await requestAuthorizationOrThrow();
    } catch (e) {
      debugPrint('[MacNotificationBridge] requestAuthorization error: $e');
      return false;
    }
  }

  /// 交互授权使用严格入口：false 仅表示未授权，通道异常及缺失结果交给调用者处理。
  /// 旧的后台调用继续通过 requestAuthorization 将异常收敛为 false。
  Future<bool> requestAuthorizationOrThrow() async {
    if (!_supported) return false;
    if (_linux != null) return _linux!.available();
    final result = await _channel.invokeMethod<bool>('requestAuthorization');
    if (result == null) {
      throw PlatformException(
        code: 'invalid_authorization_response',
        message: 'Missing notification authorization response',
      );
    }
    return result;
  }

  /// 获取当前通知权限；桥接失败、空值或未知状态返回 unknown，不伪造首次授权状态。
  Future<String> getAuthorizationStatus() async {
    if (!_supported) {
      return 'denied';
    }
    try {
      if (_linux != null) {
        return await _linux!.available() ? 'authorized' : 'denied';
      }
      final status =
          await _channel.invokeMethod<String>('getAuthorizationStatus');
      return switch (status) {
        'authorized' || 'provisional' || 'denied' || 'notDetermined' => status!,
        _ => 'unknown',
      };
    } catch (e) {
      debugPrint('[MacNotificationBridge] getAuthorizationStatus error: $e');
      return 'unknown';
    }
  }

  /// 发送一条系统本地通知。
  Future<bool> showNotification({
    required String id,
    required String title,
    String body = '',
    String subtitle = '',
    String? iconPath,
    Map<String, dynamic>? payload,
  }) async {
    if (!_supported) {
      return false;
    }
    try {
      if (_linux != null) {
        return await _linux!.show(
          id: id, title: title, body: body, subtitle: subtitle,
          iconPath: iconPath, payload: payload,
        );
      }
      final result = await _channel.invokeMethod<bool>('showNotification', {
        'id': id,
        'title': title,
        'body': body,
        'subtitle': subtitle,
        if (iconPath != null && iconPath.isNotEmpty) 'iconPath': iconPath,
        'payload': payload ?? <String, dynamic>{},
      });
      return result ?? false;
    } catch (e) {
      debugPrint('[MacNotificationBridge] showNotification error: $e');
      return false;
    }
  }

  /// 发送带接收/拒绝操作的来件通知；旧版桥接或发送失败返回 false，由来件协调器兜底。
  Future<bool> showIncomingFileOffer({
    required String id,
    required String title,
    required String body,
    required String acceptLabel,
    required String rejectLabel,
    required Map<String, dynamic> payload,
  }) async {
    if (!_supported) return false;
    try {
      if (_linux != null) {
        return await _linux!.show(
          id: id, title: title, body: body, payload: payload,
          accept: acceptLabel, reject: rejectLabel,
        );
      }
      return await _channel.invokeMethod<bool>('showIncomingFileOffer', {
            'id': id,
            'title': title,
            'body': body,
            'acceptLabel': acceptLabel,
            'rejectLabel': rejectLabel,
            'payload': payload,
          }) ??
          false;
    } catch (e) {
      debugPrint('[MacNotificationBridge] showIncomingFileOffer error: $e');
      return false;
    }
  }

  /// 移除指定标识符的已交付及待发送通知。
  Future<void> removeNotification(String id) async {
    if (!_supported) return;
    try {
      if (_linux != null) return await _linux!.removeWhere((key) => key == id);
      await _channel.invokeMethod('removeNotification', {'id': id});
    } catch (e) {
      debugPrint('[MacNotificationBridge] removeNotification error: $e');
    }
  }

  /// 移除当前应用的所有已交付通知。
  Future<void> removeAllNotifications() async {
    if (!_supported) return;
    try {
      if (_linux != null) return await _linux!.removeWhere((_) => true);
      await _channel.invokeMethod('removeAllNotifications');
    } catch (e) {
      debugPrint('[MacNotificationBridge] removeAllNotifications error: $e');
    }
  }

  /// 仅移除标识符使用指定前缀的已交付及待发送通知。
  Future<void> removeNotificationsWithPrefix(String prefix) async {
    if (!_supported) return;
    try {
      if (_linux != null) return await _linux!.removeWhere((key) => key.startsWith(prefix));
      await _channel.invokeMethod('removeNotificationsWithPrefix', {
        'prefix': prefix,
      });
    } catch (e) {
      debugPrint(
        '[MacNotificationBridge] removeNotificationsWithPrefix error: $e',
      );
    }
  }

  /// 打开系统通知设置面板。
  Future<void> openNotificationSettings() async {
    if (!_supported) return;
    try {
      if (_linux != null) return await _linux!.openSettings();
      await _channel.invokeMethod('openNotificationSettings');
    } catch (e) {
      debugPrint('[MacNotificationBridge] openNotificationSettings error: $e');
    }
  }

  /// 向原生端通知 Flutter 已就绪，并取回启动期间缓存的点击事件。
  Future<List<Map<String, dynamic>>> ready() async {
    if (!_supported || _linux != null) return [];
    try {
      final clicks = await _channel.invokeListMethod<Map>('ready');
      if (clicks == null) return [];
      return clicks.map((c) => Map<String, dynamic>.from(c)).toList();
    } catch (e) {
      debugPrint('[MacNotificationBridge] ready error: $e');
      return [];
    }
  }

  void dispose() {
    unawaited(_linux?.dispose());
    _clickStreamController.close();
  }
}
