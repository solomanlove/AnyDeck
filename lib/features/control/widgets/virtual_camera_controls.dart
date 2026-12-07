import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/widget/app_dropdown.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/scrcpy/device_capture_compatibility.dart';
import '../../../core/virtual_camera/virtual_camera_controller.dart';
import '../../apps/controller/camera_preview_controller.dart';

/// 设置中的系统摄像头入口。deviceId 指定要共享的 Android 设备，未连接时仍可管理扩展。
/// 用户开启共享后，离开设置页会保留原生服务。
class VirtualCameraControls extends ConsumerStatefulWidget {
  const VirtualCameraControls({super.key, required this.deviceId});
  final String? deviceId;

  @override
  ConsumerState<VirtualCameraControls> createState() =>
      _VirtualCameraControlsState();
}

class _VirtualCameraControlsState extends ConsumerState<VirtualCameraControls> {
  bool _front = false;

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(virtualCameraHostProvider)) return const SizedBox.shrink();
    final state = ref.watch(virtualCameraProvider);
    final controller = ref.read(virtualCameraProvider.notifier);
    final deviceId = widget.deviceId;
    final online =
        deviceId != null && ref.watch(deviceOnlineProvider(deviceId));
    final sdk = deviceId == null
        ? null
        : ref.watch(captureSdkProvider(deviceId)).value;
    final ownsDevice = deviceId != null && state.ownsDevice(deviceId);
    final front = ownsDevice ? state.front : _front;
    final canEnable = state.ready && online && (sdk ?? 0) >= 31 && !state.busy;
    final l10n = context.l10n;

    Future<void> enable(bool facing) async {
      if (deviceId == null) return;
      await controller.enable(
        deviceId: deviceId,
        front: facing,
        stopPreview: () async {
          final preview = cameraPreviewProvider(deviceId);
          if (ref.read(preview.exists)) await ref.read(preview.notifier).stop();
        },
        labels: {
          'title': 'AnyDeck Camera',
          'front': l10n.t('cameraFront'),
          'back': l10n.t('cameraBack'),
          'stop': l10n.t('virtualCameraStop'),
        },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(),
        Text(
          l10n.t('virtualCameraTitle'),
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 4),
        Text(l10n.t('virtualCameraIntro')),
        Text(l10n.t(state.messageKey)),
        if (state.busy) const LinearProgressIndicator(),
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (state.activation == 'needsApproval')
              OutlinedButton(
                key: const ValueKey('virtual-camera-open-settings'),
                onPressed: state.busy ? null : controller.openSettings,
                child: Text(l10n.t('virtualCameraOpenSettings')),
              ),
            if (!state.installed &&
                !state.registeredWithoutDevice &&
                state.activation != 'needsApproval')
              OutlinedButton(
                onPressed: state.supported && !state.busy
                    ? controller.activate
                    : null,
                child: Text(l10n.t('virtualCameraInstall')),
              ),
            if (state.installed && state.activation == 'ready')
              OutlinedButton(
                onPressed: state.busy ? null : controller.activate,
                child: Text(l10n.t('virtualCameraUpdate')),
              ),
            if (state.installed || state.registeredWithoutDevice)
              TextButton(
                onPressed: state.busy ? null : controller.deactivate,
                child: Text(l10n.t('virtualCameraUninstall')),
              ),
            if (state.ready || ownsDevice)
              AppDropdownButton<bool>(
                key: const ValueKey('virtual-camera-lens'),
                value: front,
                items: [
                  DropdownMenuItem(
                    value: false,
                    child: Text(l10n.t('cameraBack')),
                  ),
                  DropdownMenuItem(
                    value: true,
                    child: Text(l10n.t('cameraFront')),
                  ),
                ],
                onChanged: !state.busy && (!ownsDevice || canEnable)
                    ? (value) {
                        if (value == null) return;
                        setState(() => _front = value);
                        if (ownsDevice) enable(value);
                      }
                    : null,
              ),
          ],
        ),
        SwitchListTile.adaptive(
          key: const ValueKey('virtual-camera-enable'),
          activeTrackColor: Theme.of(context).colorScheme.primary,
          activeThumbColor: Theme.of(context).colorScheme.onPrimary,
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.t('virtualCameraEnable')),
          subtitle: Text(l10n.t('virtualCameraLifetime')),
          value: ownsDevice,
          onChanged: ownsDevice && !state.busy
              ? (_) => controller.disable()
              : canEnable
              ? (_) => enable(front)
              : null,
        ),
      ],
    );
  }
}
