part of 'camera_preview_view.dart';

/// 摄像头预览工具栏的快门。传入当前设备 [deviceId]，通过 [front] 选择镜头。
/// 双摄工具栏为每路各放一个按钮，传入 [dual] 在按钮上标明镜头。
class _CameraPhotoButton extends ConsumerWidget {
  const _CameraPhotoButton({
    required this.deviceId,
    required this.front,
    this.dual = false,
  });

  final String deviceId;
  final bool front;
  final bool dual;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasFrame = ref.watch(
      cameraPreviewProvider(deviceId)
          .select((preview) => preview.photoTextureId(front: front) != null),
    );
    final saving = ref.watch(cameraPhotoProvider(deviceId));
    final label = dual
        ? (front ? 'cameraPhotoFront' : 'cameraPhotoBack')
        : 'cameraTakePhoto';
    return OutlinedButton.icon(
      onPressed: hasFrame && !saving ? () => _takePhoto(context, ref) : null,
      icon: const Icon(Icons.photo_camera_outlined),
      label: Text(context.l10n.t(label)),
    );
  }

  Future<void> _takePhoto(BuildContext context, WidgetRef ref) async {
    try {
      final path = await ref
          .read(cameraPhotoProvider(deviceId).notifier)
          .takePhoto(front: front);
      if (context.mounted && path != null) {
        AppToast.show(
          context,
          context.l10n.t('cameraPhotoSaved').replaceAll('{path}', path),
        );
      }
    } catch (error) {
      if (context.mounted) {
        final key = error is CameraPreviewException
            ? error.messageKey
            : 'cameraPhotoSaveFailed';
        AppToast.show(context, context.l10n.t(key), isError: true);
      }
    }
  }
}
