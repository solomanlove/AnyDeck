import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';

import '../providers/app_providers.dart';
import '../virtual_camera/windows_camera.dart';
import 'rust_device_session.dart';

import 'embedded_scrcpy_service.dart';
import 'scrcpy_camera_options.dart';
import 'windows_camera_photo.dart';
import 'host_media_capabilities.dart';

const _textures = MethodChannel('anydeck/rust_texture');
const _frontCameraKind = 3;

/// 按下快门时从指定预览纹理取一帧，返回原生层完成 JPEG 写入后的路径。
Future<String> saveCameraPhoto({
  required int textureId,
  required String directory,
  required bool front,
}) async {
  try {
    if (Platform.isWindows || Platform.isLinux) {
      final handle = await _textures.invokeMethod<int>('cameraFrameHandle', {
        'textureId': textureId,
      });
      if (handle == null) throw const CameraPreviewException('cameraPhotoNoFrame');
      final saved = Platform.isLinux
          ? await saveLinuxCameraPhoto(handle, directory, front)
          : await saveWindowsCameraPhoto(handle, directory, front);
      if (saved == null) throw const CameraPreviewException('cameraPhotoNoFrame');
      return saved;
    }
    final path = await _textures.invokeMethod<String>('saveCameraPhoto', {
      'textureId': textureId,
      'directory': directory,
      'front': front,
      'quarterTurns': ScrcpyCameraOptions.previewQuarterTurns(front: front),
    });
    if (path == null || path.isEmpty) {
      throw const CameraPreviewException('cameraPhotoSaveFailed');
    }
    return path;
  } on FileSystemException {
    throw const CameraPreviewException('cameraPhotoSaveFailed');
  } on MissingPluginException {
    // 热重载可更新快门按钮，而原生方法需要重新构建并启动 macOS 宿主。
    throw const CameraPreviewException('cameraPhotoHostUpdateRequired');
  } on PlatformException catch (error) {
    if (error.code == 'cameraPhotoNoFrame') {
      throw const CameraPreviewException('cameraPhotoNoFrame');
    }
    throw const CameraPreviewException('cameraPhotoSaveFailed');
  }
}

/// 可替换的内嵌摄像头会话边界，测试不调用真实传感器或启动外部窗口。
abstract class CameraBackend {
  Future<int> start();
  Future<Map<String, int>?> videoSize();
  Future<int> get exited;
  void cancel();
  Future<void> stop();
}

final cameraBackendFactoryProvider =
    Provider<CameraBackend Function(String, bool)>(
      (ref) => _cameraFactory(ref, systemFormat: false),
    );

/// 电脑扩展的私下预览使用同一采集后端，在原生层套用系统输出格式。
final privateCameraBackendFactoryProvider =
    Provider<CameraBackend Function(String, bool)>(
      (ref) => _cameraFactory(ref, systemFormat: true),
    );

CameraBackend Function(String, bool) _cameraFactory(
  Ref ref, {
  required bool systemFormat,
}) {
  final service = ref.watch(embeddedScrcpyServiceProvider);
  final adb = ref.watch(adbServiceProvider);
  return (deviceId, front) => RustCameraBackend(
    RustDeviceSession(
      adb: adb.executable,
      deviceId: deviceId,
      resolveJar: service.extractScrcpyServerJar,
      kind: front ? _frontCameraKind : 0,
    ),
    systemFormat: systemFormat,
  );
}

/// 摄像头控制/ADB/解码在 Rust，Swift 仅为 Flutter 注册 CVPixelBuffer Texture。
class RustCameraBackend implements CameraBackend {
  RustCameraBackend(this.session, {this.systemFormat = false});
  final RustDeviceSession session;
  final bool systemFormat;
  static const _virtualCamera = MethodChannel('anydeck/virtual_camera');
  int? _texture;
  int? _previewLease;
  Future<int>? _starting;
  Future<void>? _stopping;
  bool _cancelled = false;

  @override
  Future<int> start() => _starting = _start();
  Future<int> _start() async {
    if (!HostMediaCapabilities.supportsDeviceCapture ||
        (Platform.isLinux && systemFormat)) {
      throw const CameraPreviewException('cameraPlatformRequired');
    }
    // 原生租约跨 Engine 防止本地预览和会议采集抢占同设备镜头。
    if (Platform.isMacOS) await _acquirePreview();
    if (_cancelled) throw const CameraPreviewException('cameraStopped');
    await session.start();
    if (_cancelled) throw const CameraPreviewException('cameraStopped');
    if (Platform.isWindows && systemFormat) WindowsCamera.instance.attach(session);
    final registering = _textures.invokeMethod<int>(
      systemFormat && !Platform.isWindows ? 'registerCameraOutput' : 'register',
      {
        'handle': session.handle,
        if (systemFormat) 'deviceId': session.deviceId,
        if (systemFormat) 'front': session.kind == _frontCameraKind,
      },
    );
    unawaited(
      registering
          .then((texture) async {
            if (_cancelled && texture != null) {
              await _textures.invokeMethod<void>('unregister', {
                'textureId': texture,
              });
            }
          })
          .catchError((Object _) {}),
    );
    _texture = await registering.timeout(const Duration(seconds: 3));
    if (_texture == null) {
      throw const CameraPreviewException('cameraStartFailed');
    }
    return _texture!;
  }

  @override
  Future<Map<String, int>?> videoSize() async {
    if (!systemFormat) return session.videoSize();
    if (Platform.isWindows) return {'width': 1280, 'height': 720};
    return _textures.invokeMapMethod<String, int>('cameraOutputSize', {
      'textureId': _texture,
    });
  }

  Future<void> _acquirePreview() async {
    var abandoned = false;
    final acquiring = _virtualCamera.invokeMethod<int>('acquirePreview', {
      'deviceId': session.deviceId,
      if (systemFormat) 'exclusive': true,
    });
    unawaited(acquiring.then((token) async {
      if (abandoned && token != null) await _releasePreview(token);
    }).catchError((Object _) {}));
    try {
      _previewLease = await acquiring.timeout(const Duration(seconds: 3),
        onTimeout: () {
          abandoned = true;
          throw const CameraPreviewException('virtualCameraPreviewBlocked');
        });
    } on MissingPluginException {
      // 兼容尚未接入此原生插件的旧构建和假通道测试。
      if (systemFormat) {
        throw const CameraPreviewException('virtualCameraPreviewUnavailable');
      }
    } on PlatformException {
      throw const CameraPreviewException('virtualCameraPreviewBlocked');
    }
  }

  Future<void> _releasePreview(int token) async {
    try {
      await _virtualCamera.invokeMethod<void>('releasePreview', {'token': token})
          .timeout(const Duration(seconds: 3));
    } on MissingPluginException {
      // 旧插件无租约，真实 Engine 销毁路径由原生兜底释放。
    }
  }
  @override
  Future<int> get exited => session.exited.then((_) => 0);
  @override
  void cancel() {
    _cancelled = true;
    session.cancel();
  }

  @override
  Future<void> stop() => _stopping ??= _stop();
  Future<void> _stop() async {
    cancel();
    try {
      await _starting;
    } catch (_) {}
    try {
      if (_texture != null) {
        await _textures
            .invokeMethod<void>('unregister', {'textureId': _texture})
            .timeout(const Duration(seconds: 3));
      }
    } finally {
      try {
        if (Platform.isWindows && systemFormat) WindowsCamera.instance.detach(session);
        await session.stop();
      } finally {
        final lease = _previewLease;
        _previewLease = null;
        if (lease != null) await _releasePreview(lease);
      }
    }
  }
}
