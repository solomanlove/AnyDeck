// Windows 主引擎持有共享会话。私下预览和共享使用相同的 720p 旋转逻辑。
import 'dart:async';
import 'dart:ffi';

import 'package:flutter/services.dart';

import '../scrcpy/rust_device_bridge.dart';
import '../scrcpy/rust_device_session.dart';
import '../scrcpy/scrcpy_camera_options.dart';
import 'virtual_camera_state.dart';

class WindowsCamera {
  static final instance = WindowsCamera();
  static final _call = RustDeviceBridge.instance.library
      .lookupFunction<
        Int32 Function(Uint64, Uint8, Uint8),
        int Function(int, int, int)
      >('anydeck_windows_camera');
  final _turns = <(String, bool), int>{};
  final _sessions = <(String, bool), RustDeviceSession>{};
  RustDeviceSession? _shared;
  bool _busy = false;
  int? _texture;
  static const _textures = MethodChannel('anydeck/rust_texture');

  // 旋转配置按设备和镜头隔离，切换镜头不会沿用另一侧的方向。
  void attach(RustDeviceSession session, {bool share = false}) {
    final front = session.kind == 3;
    final key = (session.deviceId, front);
    final turns =
        _turns[key] ?? ScrcpyCameraOptions.previewQuarterTurns(front: front);
    if (_call(session.handle, share ? 2 : 1, turns) != 0) {
      throw PlatformException(code: 'cameraStartFailed');
    }
    _sessions[key] = session;
    _turns[key] = turns;
  }

  void detach(RustDeviceSession session) {
    final key = (session.deviceId, session.kind == 3);
    if (_sessions[key] != session) return;
    _sessions.remove(key);
    _call(session.handle, 5, 0);
  }

  Future<void> rotate(String device, bool front, bool clockwise) async {
    final key = (device, front);
    final session = _sessions[key];
    final turns = ((_turns[key] ?? 0) + (clockwise ? 1 : 3)) % 4;
    if (session == null || _call(session.handle, 3, turns) != 0) {
      throw PlatformException(code: 'cameraUnavailable');
    }
    _turns[key] = turns;
  }

  VirtualCameraState status() {
    final session = _shared;
    final ready = session != null || _call(0, 0, 0) == 1;
    final connected = session != null && _call(session.handle, 4, 0) == 1;
    return VirtualCameraState(
      supported: true,
      installed: ready,
      activation: ready ? 'ready' : 'notInstalled',
      managementBlocker: ready
          ? 'virtualCameraReady'
          : 'virtualCameraNotInstalled',
      deviceId: session?.deviceId,
      front: session?.kind == 3,
      enabled: session != null,
      clients: connected ? 1 : 0,
      streaming: connected,
      busy: _busy,
    );
  }

  Future<({int textureId, int width, int height})> preview(String id) async {
    if (_shared?.deviceId != id || _texture == null) {
      throw PlatformException(code: 'virtualCameraPreviewShareRequired');
    }
    return (textureId: _texture!, width: 1280, height: 720);
  }

  Future<VirtualCameraState> configure(Map<String, Object?> args) async {
    if (_busy) throw PlatformException(code: 'cameraUnavailable');
    _busy = true;
    try {
      final old = _shared;
      if (old != null) await _close(old);
      if (args['enabled'] == true) {
        final session = RustDeviceSession(
          adb: args['adbPath']! as String,
          deviceId: args['deviceId']! as String,
          resolveJar: () async => args['jarPath']! as String,
          kind: args['front'] == true ? 3 : 0,
        );
        try {
          await session.start();
          attach(session, share: true);
          _texture = await _textures.invokeMethod<int>('register', {
            'handle': session.handle,
          });
          if (_texture == null) {
            throw PlatformException(code: 'cameraStartFailed');
          }
          _shared = session;
          unawaited(
            session.exited
                .then((_) async {
                  if (_shared == session) await _close(session);
                })
                .catchError((Object _) {}),
          );
        } catch (_) {
          detach(session);
          await session.stop();
          rethrow;
        }
      }
    } finally {
      _busy = false;
    }
    return status();
  }

  Future<void> _close(RustDeviceSession session) async {
    _shared = null;
    detach(session);
    final texture = _texture;
    _texture = null;
    try {
      await _textures.invokeMethod<void>('unregister', {'textureId': texture});
    } finally {
      await session.stop();
    }
  }
}
