import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/settings/app_settings_controller.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/scrcpy/embedded_camera_backend.dart';
import '../../../core/scrcpy/scrcpy_camera_options.dart';
import 'camera_preview_controller.dart';

final cameraPhotoProvider = NotifierProvider.autoDispose
    .family<CameraPhotoController, bool, String>(CameraPhotoController.new);

/// 每台设备同一时间只保存一张照片，预览的启停独立于文件写入。
class CameraPhotoController extends Notifier<bool> {
  CameraPhotoController(this.deviceId);

  final String deviceId;

  @override
  bool build() => false;

  /// 按当前的文件保存设置拍摄所选镜头。重复点击返回空结果。
  Future<String?> takePhoto({required bool front}) async {
    if (state) return null;
    final textureId = ref
        .read(cameraPreviewProvider(deviceId))
        .photoTextureId(front: front);
    if (textureId == null) {
      throw const CameraPreviewException('cameraPhotoNoFrame');
    }
    final directory = ref
        .read(hostPlatformServiceProvider)
        .getSaveDirectory(ref.read(appSettingsProvider).screenshotSavePath);
    state = true;
    try {
      return await saveCameraPhoto(
        textureId: textureId,
        directory: directory,
        front: front,
      );
    } finally {
      if (ref.mounted) state = false;
    }
  }
}
