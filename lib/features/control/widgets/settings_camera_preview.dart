import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/widget/app_toast.dart';
import '../../../app/widget/settings_group.dart';
import '../../../core/virtual_camera/virtual_camera_controller.dart';
import '../../../core/virtual_camera/virtual_camera_output_preview.dart';
import '../../apps/controller/camera_preview_controller.dart';

/// 电脑扩展设置的取景区。[deviceId] 和 [front] 决定私下取景的手机与镜头，
/// [shared] 为真时读取系统扩展输出。[canStartPrivate] 表示所选设备可单独打开镜头。
/// 将其作为设置卡片的一行使用，关闭预览仅回收该页面的资源。
class SettingsCameraPreview extends ConsumerStatefulWidget {
  const SettingsCameraPreview({
    super.key,
    required this.deviceId,
    required this.front,
    required this.shared,
    required this.canStartPrivate,
    required this.sharingBusy,
  });
  final String? deviceId;
  final bool front;
  final bool shared;
  final bool canStartPrivate;
  final bool sharingBusy;

  @override
  ConsumerState<SettingsCameraPreview> createState() =>
      _SettingsCameraPreviewState();
}

class _SettingsCameraPreviewState extends ConsumerState<SettingsCameraPreview> {
  bool _open = false;
  int _revision = 0;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onHide: _close);
  }

  @override
  void didUpdateWidget(covariant SettingsCameraPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_open) return;
    if (widget.deviceId != oldWidget.deviceId ||
        (oldWidget.shared && !widget.shared)) {
      // 停止共享后不会自动转为私下采集。再次打开私下预览需要用户操作。
      _revision++;
      _open = false;
    } else if (!widget.shared && widget.front != oldWidget.front) {
      final revision = ++_revision;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && revision == _revision) {
          unawaited(_startPrivate(revision));
        }
      });
    }
  }

  Future<void> _startPrivate(int revision) async {
    final id = widget.deviceId;
    if (id == null || !widget.canStartPrivate || widget.shared) return;
    final provider = privateSettingsCameraProvider(id);
    final camera = ref.read(provider.notifier);
    final previous = ref.read(provider);
    if (previous.busy || previous.textureId != null) await camera.stop();
    if (!mounted ||
        revision != _revision ||
        !_open ||
        widget.shared ||
        widget.sharingBusy) {
      return;
    }
    camera.selectFront(widget.front);
    await camera.start();
  }

  void _close() {
    if (!mounted || !_open) return;
    _revision++;
    setState(() => _open = false);
    final id = widget.deviceId;
    if (!widget.shared && id != null) {
      unawaited(ref.read(privateSettingsCameraProvider(id).notifier).stop());
    }
  }

  void _show() {
    setState(() => _open = true);
    final revision = ++_revision;
    if (!widget.shared) unawaited(_startPrivate(revision));
  }

  Future<void> _rotate(bool clockwise) async {
    final id = widget.deviceId;
    if (id == null) return;
    try {
      await ref
          .read(virtualCameraProvider.notifier)
          .rotateOutput(
            deviceId: id,
            front: widget.front,
            clockwise: clockwise,
          );
    } catch (_) {
      if (mounted && _open && widget.deviceId == id) {
        AppToast.show(
          context,
          context.l10n.t('virtualCameraRotationFailed'),
          isError: true,
        );
      }
    }
  }

  @override
  void dispose() {
    _revision++;
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final id = widget.deviceId;
    final local = id == null
        ? null
        : ref.watch(privateSettingsCameraProvider(id));
    final source = _open && widget.shared && id != null
        ? ref.watch(virtualCameraOutputPreviewProvider(id))
        : null;
    final canOpen =
        !widget.sharingBusy && (widget.shared || widget.canStartPrivate);
    VirtualCameraPreviewFrame? frame = source?.asData?.value;
    if (_open &&
        !widget.shared &&
        local != null &&
        local.front == widget.front &&
        local.textureId != null &&
        local.width > 0 &&
        local.height > 0) {
      frame = (
        textureId: local.textureId!,
        width: local.width,
        height: local.height,
      );
    }
    final hint = widget.shared
        ? 'virtualCameraPreviewShared'
        : 'virtualCameraPreviewPrivate';
    final status = widget.shared
        ? switch (source?.error) {
            null => 'cameraWaitingFrame',
            PlatformException(code: 'virtualCameraPreviewShareRequired') =>
              'virtualCameraPreviewShareRequired',
            _ => 'virtualCameraPreviewUnavailable',
          }
        : local?.messageKey ?? 'cameraWaitingFrame';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsControlRow(
          label: l10n.t('virtualCameraPreviewTitle'),
          subtitle: l10n.t(hint),
          child: OutlinedButton.icon(
            key: const ValueKey('settings-camera-preview-toggle'),
            onPressed: _open
                ? _close
                : canOpen
                ? _show
                : null,
            icon: Icon(
              _open ? Icons.visibility_off_outlined : Icons.visibility_outlined,
            ),
            label: Text(
              l10n.t(
                _open
                    ? 'virtualCameraPreviewClose'
                    : 'virtualCameraPreviewOpen',
              ),
            ),
          ),
        ),
        if (_open) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: AspectRatio(
                  aspectRatio: frame == null
                      ? 16 / 9
                      : frame.width / frame.height,
                  child: frame == null
                      ? ColoredBox(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                          child: Center(
                            child: Text(
                              l10n.t(status),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      : Texture(textureId: frame.textureId),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton.icon(
                  onPressed: frame != null && !widget.sharingBusy
                      ? () => _rotate(false)
                      : null,
                  icon: const Icon(Icons.rotate_left),
                  label: Text(l10n.t('virtualCameraRotateLeft')),
                ),
                TextButton.icon(
                  onPressed: frame != null && !widget.sharingBusy
                      ? () => _rotate(true)
                      : null,
                  icon: const Icon(Icons.rotate_right),
                  label: Text(l10n.t('virtualCameraRotateRight')),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
