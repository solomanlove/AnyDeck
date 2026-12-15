import 'dart:async';

import 'package:desktop_multi_window/desktop_multi_window.dart';

import 'foldable_screen_session.dart';

/// 同一 ADB 连接的控制页和整机投屏窗口配对。只传操作意图，屏幕状态各自回读。
class FoldableScreenChannel {
  FoldableScreenChannel(String deviceId)
    : _channel = WindowMethodChannel(
        'any_deck/foldable_screen/${Uri.encodeComponent(deviceId)}',
        mode: ChannelMode.bidirectional,
      );

  final WindowMethodChannel _channel;
  static final _pending = <String, Future<void>>{};
  static const _timeout = Duration(seconds: 30);
  bool _registered = false;
  bool _peerWaiting = false;

  /// 同一连接串行注册和注销，其他设备不等待；完成即释放队列。
  void _enqueue(Future<void> Function() operation) {
    final name = _channel.name;
    final previous = _pending[name];
    final task = () async {
      await previous;
      try {
        await operation();
      } catch (_) {
        // 未加载桌面插件时仍可独立切屏，设备端的文件锁始终有效。
        _registered = false;
      }
    }();
    _pending[name] = task;
    unawaited(
      task.whenComplete(() {
        if (_pending[name] == task) _pending.remove(name);
      }),
    );
  }

  /// 只有当前连接确认具备切屏能力后才注册。
  void listen({
    required Future<bool> Function(bool automatic, bool hasSession) onChange,
    required void Function() onFinished,
  }) {
    _enqueue(() async {
      await _channel.setMethodCallHandler((call) async {
        if (call.method == 'finished') {
          onFinished();
          return null;
        }
        if ((call.method != 'toggle' && call.method != 'automatic') ||
            call.arguments is! bool) {
          return FoldableScreenError.failed.name;
        }
        try {
          final handled = await onChange(
            call.method == 'automatic',
            call.arguments as bool,
          );
          return handled ? 'handled' : 'local';
        } on FoldableScreenError catch (error) {
          return error.name;
        }
      });
      _registered = true;
    });
  }

  /// 仅在没有配对窗口或对方明确交还操作时本地执行，响应超时不能重发切屏。
  Future<bool> tryChange({
    required bool automatic,
    required bool hasSession,
  }) async {
    await _pending[_channel.name]?.timeout(const Duration(seconds: 2));
    if (!_registered) return false;
    try {
      final reply = await _channel
          .invokeMethod<String>(automatic ? 'automatic' : 'toggle', hasSession)
          .timeout(_timeout);
      if (reply == 'local') {
        _peerWaiting = true;
        return false;
      }
      if (reply == 'handled') return true;
      throw FoldableScreenError.values.firstWhere(
        (error) => error.name == reply,
        orElse: () => FoldableScreenError.failed,
      );
    } on WindowChannelException catch (error) {
      if (error.code == 'CHANNEL_UNREGISTERED' ||
          error.code == 'CHANNEL_NOT_FOUND') {
        return false;
      }
      rethrow;
    }
  }

  /// 对端正等待本地完成时立即解锁并回读，窗口已关闭则无需重试。
  Future<void> finished() async {
    if (!_registered || !_peerWaiting) return;
    _peerWaiting = false;
    try {
      await _channel
          .invokeMethod<void>('finished')
          .timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  void dispose() {
    _enqueue(() async {
      if (!_registered) return;
      await finished();
      _registered = false;
      await _channel.setMethodCallHandler(null);
    });
  }
}
