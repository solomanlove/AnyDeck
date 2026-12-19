import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../logging/app_log_recorder.dart';
import 'windows_ios_usb.dart';

/// macOS 和 Windows 原生 USB 采集桥接；返回 Texture ID，不经过 Dart 图像拷贝或 MJPEG。
class IosUsbMirrorService {
  static const channel = MethodChannel('anydeck/ios_usb_capture');
  final Map<String, int> _textures = {};
  final Map<String, Future<int>> _starting = {};
  int? texture(String udid) => _textures[udid];

  Future<int> start(String udid, {bool audioEnabled = true}) {
    if (!Platform.isMacOS && !Platform.isWindows) {
      throw UnsupportedError('iosUsbMacOnly');
    }
    if (_textures[udid] case final id?) {
      unawaited(setGlobalAudioEnabled(audioEnabled, udid: udid));
      return Future.value(id);
    }
    return _starting.putIfAbsent(
      udid,
      () => _start(udid, audioEnabled: audioEnabled),
    );
  }

  /// 动态更新当前窗口引擎内 iOS USB 采集的音频转发开关。
  static Future<void> setGlobalAudioEnabled(
    bool enabled, {
    String? udid,
  }) async {
    if (Platform.isWindows) {
      WindowsIosUsb.mute(!enabled, udid);
      return;
    }
    if (!Platform.isMacOS) return;
    try {
      await channel.invokeMethod<void>('setAudioEnabled', {
        'audioEnabled': enabled,
        'udid': ?udid,
      });
    } catch (_) {}
  }

  /// 调整当前 USB 会话的播放音量，返回实际百分比。转发已关闭时返回空。
  Future<int?> adjustVolume(String udid, {required bool increase}) =>
      Platform.isWindows
      ? Future.value(WindowsIosUsb.require(udid).adjust(increase))
      : channel
            .invokeMethod<int>('adjustVolume', {
              'udid': udid,
              'increase': increase,
            })
            .timeout(const Duration(seconds: 3));

  Future<int> _start(String udid, {required bool audioEnabled}) async {
    try {
      AppLogRecorder.instance.record(
        'USB capture start: $udid (audio=$audioEnabled)',
        tag: 'ios-video',
      );
      if (Platform.isWindows) {
        final texture = await WindowsIosUsb.start(udid, audioEnabled);
        _textures[udid] = texture;
        return texture;
      }
      final id = await channel.invokeMethod<int>('start', {
        'udid': udid,
        'audioEnabled': audioEnabled,
      });
      if (id == null || id == 0) throw StateError('iosUsbTextureFailed');
      _textures[udid] = id;
      AppLogRecorder.instance.record(
        'USB first frame ready; texture=$id',
        tag: 'ios-video',
      );
      return id;
    } catch (error) {
      AppLogRecorder.instance.record(
        'USB capture failed: $error',
        tag: 'ios-video',
        level: 'E',
      );
      rethrow;
    } finally {
      _starting.remove(udid);
    }
  }

  Future<Map<String, dynamic>> status(String udid) async => Platform.isWindows
      ? WindowsIosUsb.require(udid).status()
      : Map<String, dynamic>.from(
          await channel.invokeMapMethod<String, dynamic>('status', {
                'udid': udid,
              }) ??
              {},
        );

  /// 在当前 Flutter Engine 已建立的 USB 采集会话上录制，macOS 保存 MOV，Windows 保存 MP4。
  Future<void> startRecording(String udid, String path) async {
    if (Platform.isWindows) {
      return WindowsIosRecording.start(
        WindowsIosUsb.require(udid).handle,
        path,
      );
    }
    if (!Platform.isMacOS || !_textures.containsKey(udid)) {
      throw StateError('iosUsbRecordingUnavailable');
    }
    await channel.invokeMethod<void>('startRecording', {
      'udid': udid,
      'path': path,
    });
  }

  Future<String> stopRecording(String udid) async {
    final path = Platform.isWindows
        ? await WindowsIosRecording.stop(WindowsIosUsb.require(udid).handle)
        : await channel.invokeMethod<String>('stopRecording', {'udid': udid});
    if (path == null || path.isEmpty) {
      throw StateError('iosUsbRecordingUnavailable');
    }
    return path;
  }

  Future<void> stop(String udid) async {
    if (!_textures.containsKey(udid) && !_starting.containsKey(udid)) return;
    _textures.remove(udid);
    if (Platform.isWindows) {
      await WindowsIosUsb.stop(udid);
    } else {
      await channel.invokeMethod<void>('stop', {'udid': udid});
    }
    // 原生 stop 会取消尚未收到首帧的启动请求，避免迟到结果复活已关闭会话。
    try {
      await _starting[udid];
    } catch (_) {}
    _textures.remove(udid);
  }

  void stopAll() {
    for (final udid in {..._textures.keys, ..._starting.keys}) {
      stop(udid);
    }
  }
}
