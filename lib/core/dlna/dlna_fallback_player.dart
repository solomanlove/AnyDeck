import 'dart:async';
import 'dart:convert';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../app/window/mirror/debug_mirror_window_startup.dart';
import 'dlna_window_readiness.dart';

/// 在独立 Flutter 窗口中使用内置 libmpv；媒体 URL 只通过窗口通道传递。
class DlnaFallbackPlayer {
  DlnaFallbackPlayer({
    required this.onStopped,
    required this.onFailed,
    this.onPinChanged,
    this.onAction,
    this.airplay = false,
  });

  final void Function() onStopped;
  final void Function(String) onFailed;
  final void Function(bool)? onPinChanged;
  final Future<void> Function(Object?)? onAction;
  final bool airplay;
  late final _events = WindowMethodChannel(
    airplay ? 'any_deck/airplay_video_events' : 'any_deck/dlna_fallback_events',
    mode: ChannelMode.unidirectional,
  );
  WindowController? _window;
  int _startupGeneration = 0;
  bool _registered = false;
  bool _mediaActive = false;
  String _pinLabel = '';
  String _unpinLabel = '';

  bool get isActive => _mediaActive;
  bool get hasWindow => _window != null;

  Future<bool> open(
    String url, {
    required String title,
    required String loadingText,
    required double volume,
    required bool muted,
    bool alwaysOnTop = false,
  }) async {
    final generation = ++_startupGeneration;
    if (!_registered) {
      await _events.setMethodCallHandler(_handleEvent);
      _registered = true;
    }
    if (generation != _startupGeneration) return false;
    final window = _window ?? await startDlnaWindow<WindowController>(
      isCurrent: () => generation == _startupGeneration,
      create: () async {
        final controller = await WindowController.create(
          WindowConfiguration(
            hiddenAtLaunch: true,
            arguments: jsonEncode({'type': 'dlna_player'}),
          ),
        );
        // macOS Debug 的新 Engine 可能尚未调度 Dart 入口。
        DebugMirrorWindowStartup.watch(controller);
        return controller;
      },
      probe: (controller) => controller.invokeMethod<bool>('isFlutterReady'),
      discard: (controller) async {
        debugPrint('[DLNA] discard unready window ${controller.windowId}');
        await _closeWindow(controller);
      },
    );
    if (window == null) {
      if (generation == _startupGeneration) {
        debugPrint('[DLNA] libmpv window handshake timed out after retry');
      }
      return false;
    }
    _window = window;
    try {
      final opened = await window
          .invokeMethod<bool>('dlnaOpen', {
            if (airplay) 'airplay': true,
            'url': url,
            'title': title,
            'loadingText': loadingText,
            'volume': volume,
            'muted': muted,
            'alwaysOnTop': alwaysOnTop,
            'pinLabel': _pinLabel,
            'unpinLabel': _unpinLabel,
          })
          .timeout(const Duration(seconds: 25));
      if (opened != true) {
        throw StateError('libmpv did not render a video frame');
      }
      _mediaActive = true;
      return true;
    } catch (error) {
      debugPrint('[DLNA] libmpv fallback failed: $error');
      if (_window?.windowId == window.windowId) _window = null;
      _mediaActive = false;
      await _closeWindow(window);
      return false;
    }
  }

  Future<dynamic> _handleEvent(MethodCall call) async {
    final data = call.arguments;
    if (data is! Map || data['windowId'] != _window?.windowId) return null;
    if (call.method == 'stopped') {
      _window = null;
      _mediaActive = false;
      onStopped();
    } else if (call.method == 'failed') {
      _window = null;
      _mediaActive = false;
      onFailed('${data['detail'] ?? 'libmpv playback failed'}');
    } else if (call.method == 'playbackAction') {
      await onAction?.call(data);
    } else if (call.method == 'pinChanged' && data['pinned'] is bool) {
      onPinChanged?.call(data['pinned'] as bool);
    }
    return null;
  }

  /// 更新当前及下次创建的回退窗口图钉文案。
  Future<void> setPinLabels(String pin, String unpin) async {
    _pinLabel = pin;
    _unpinLabel = unpin;
    final window = _window;
    if (window == null) return;
    try {
      await window
          .invokeMethod<void>('dlnaSetPinLabels', {'pin': pin, 'unpin': unpin})
          .timeout(const Duration(seconds: 3));
    } catch (error) {
      debugPrint('[DLNA] fallback pin label update failed: $error');
    }
  }

  Future<T?> invoke<T>(String method, [Object? arguments]) async {
    final window = _window;
    if (window == null) return null;
    try {
      return await window
          .invokeMethod<T>(method, arguments)
          .timeout(const Duration(seconds: 3));
    } catch (error) {
      debugPrint('[DLNA] libmpv control failed: $error');
      _window = null;
      _mediaActive = false;
      unawaited(window.invokeMethod<void>('dlnaStop').catchError((_) {}));
      onStopped();
      return null;
    }
  }

  /// 标题属于发现名称同步，更新失败不能触发媒体停止或销毁播放器。
  Future<void> setTitle(String title) async {
    final window = _window;
    if (window == null) return;
    try {
      await window.invokeMethod<void>('dlnaSetTitle', title)
          .timeout(const Duration(seconds: 3));
    } catch (error) {
      debugPrint('[DLNA] fallback title update failed: $error');
    }
  }

  /// 切片源时保留窗口，只释放当前媒体并显示加载状态。
  Future<void> prepare() async {
    _startupGeneration++;
    final window = _window;
    _mediaActive = false;
    if (window == null) return;
    try {
      await window
          .invokeMethod<void>('dlnaPrepare')
          .timeout(const Duration(seconds: 3));
    } catch (error) {
      debugPrint('[DLNA] libmpv prepare failed: $error');
      await stop();
    }
  }

  Future<void> stop() async {
    _startupGeneration++;
    final window = _window;
    _window = null;
    _mediaActive = false;
    if (window == null) return;
    await _closeWindow(window);
  }

  /// 未注册通道的子窗口可能无法应答，清理不能阻塞下一次投屏。
  Future<void> _closeWindow(WindowController window) async {
    try {
      await window.hide().timeout(const Duration(seconds: 1));
    } catch (_) {}
    try {
      await window
          .invokeMethod<void>('dlnaStop')
          .timeout(const Duration(seconds: 3));
    } catch (error) {
      debugPrint('[DLNA] libmpv stop failed: $error');
    }
  }
}
