// Windows iOS 采集的 Flutter 端仅管理句柄、纹理和低频状态，媒体不经过 Dart。
import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

import '../scrcpy/rust_device_bridge.dart';

/// 同时支持 USB 和 AirPlay 的 Windows MP4 收尾。磁盘操作在独立 Isolate 执行。
class WindowsIosRecording {
  static final _paths = <int, String>{};
  static final _changes = <int, Future<void>>{};

  static Future<bool> _record(int handle, String? path) => Isolate.run(() {
    final command = RustDeviceBridge.instance.library
        .lookupFunction<
          Bool Function(Uint64, Pointer<Utf8>),
          bool Function(int, Pointer<Utf8>)
        >('anydeck_windows_ios_record');
    final pointer = path?.toNativeUtf8() ?? nullptr;
    try {
      return command(handle, pointer);
    } finally {
      if (pointer != nullptr) malloc.free(pointer);
    }
  });

  static Future<void> start(int handle, String path) async {
    if (_paths.containsKey(handle) || _changes.containsKey(handle)) {
      throw StateError('iosUsbRecordingUnavailable');
    }
    final starting = _record(handle, path).then((ok) {
      if (!ok) throw StateError('iosUsbRecordingUnavailable');
      _paths[handle] = path;
    });
    _changes[handle] = starting;
    try {
      await starting;
    } finally {
      _changes.remove(handle);
    }
  }

  static Future<String?> stop(int handle) async {
    await _changes[handle];
    final path = _paths.remove(handle);
    if (path == null) return null;
    final ending = _record(handle, null).then((ok) {
      if (!ok) throw StateError('iosRecordingFileUnavailable');
    });
    _changes[handle] = ending;
    try {
      await ending;
      return path;
    } finally {
      _changes.remove(handle);
    }
  }
}

class WindowsIosUsb {
  static const _textures = MethodChannel('anydeck/rust_texture');
  static final _sessions = <String, WindowsIosUsb>{};
  static RustDeviceBridge get _bridge => RustDeviceBridge.instance;
  static final _start = _bridge.library
      .lookupFunction<
        Uint64 Function(Pointer<Utf8>, Bool),
        int Function(Pointer<Utf8>, bool)
      >('anydeck_windows_ios_start');
  static final _volume = _bridge.library
      .lookupFunction<Int32 Function(Uint64, Uint8), int Function(int, int)>(
        'anydeck_windows_ios_volume',
      );

  WindowsIosUsb._(this.handle);
  final int handle;
  final _age = Stopwatch()..start();
  int _frames = 0;
  int? _texture;
  bool _cancelled = false;
  Future<int>? _opening;
  Future<void>? _closing;

  static WindowsIosUsb require(String id) =>
      _sessions[id] ?? (throw StateError('iosUsbCaptureStopped'));

  static Future<int> start(String id, bool audio) async {
    if (_sessions.containsKey(id)) throw StateError('iosUsbStarting');
    final name = id.toNativeUtf8();
    late final int handle;
    try {
      handle = _start(name, audio);
    } finally {
      malloc.free(name);
    }
    if (handle == 0) throw StateError('iosUsbDeviceMissing');
    final session = _sessions[id] = WindowsIosUsb._(handle);
    try {
      return await (session._opening = session._open());
    } catch (_) {
      await stop(id);
      rethrow;
    }
  }

  Future<int> _open() async {
    await _textures.invokeMethod<void>('track', {'handle': handle});
    while (!_cancelled && _age.elapsed < const Duration(seconds: 15)) {
      final status = _bridge.status(handle);
      if (status >= 2) throw StateError('iosUsbDeviceMissing');
      if (status == 1 && _bridge.decodedFrames(handle) > 0) {
        _texture = await _textures.invokeMethod<int>('register', {
          'handle': handle,
        });
        if (_cancelled || _texture == null || _texture! < 0) {
          throw StateError('iosUsbTextureFailed');
        }
        _age.reset();
        return _texture!;
      }
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    throw StateError(
      _cancelled ? 'iosUsbCaptureStopped' : 'iosUsbFirstFrameTimeout',
    );
  }

  static void mute(bool muted, String? id) {
    for (final entry in _sessions.entries) {
      if (id == null || id == entry.key) {
        _bridge.mute(entry.value.handle, muted ? 1 : 0);
      }
    }
  }

  int? adjust(bool increase) {
    final volume = _volume(handle, increase ? 1 : 2);
    return volume < 0 ? null : volume;
  }

  Map<String, dynamic> status() {
    final size = _bridge.videoSize(handle);
    final frames = _bridge.decodedFrames(handle);
    if (_frames != frames) _age.reset();
    _frames = frames;
    return {
      'closed': _cancelled || _bridge.status(handle) >= 2,
      'width': size >> 32,
      'height': size & 0xffffffff,
      'frames': frames,
      'frameAgeMs': _age.elapsedMilliseconds,
      'audioPreviewActive': _volume(handle, 0) >= 0,
    };
  }

  static Future<void> stop(String id) async {
    final session = _sessions[id];
    if (session == null) return;
    try {
      await (session._closing ??= session._close());
    } finally {
      if (_sessions[id] == session) _sessions.remove(id);
    }
  }

  Future<void> _close() async {
    _cancelled = true;
    _bridge.stop(handle);
    try {
      await _opening;
    } catch (_) {
      // 取消首帧等待时仍必须注销迟到的纹理。
    }
    try {
      await WindowsIosRecording.stop(handle);
    } finally {
      try {
        if (_texture != null) {
          await _textures.invokeMethod<void>('unregister', {
            'textureId': _texture,
          });
        }
      } finally {
        _bridge.release(handle);
        await _textures.invokeMethod<void>('untrack', {'handle': handle});
      }
    }
  }
}
