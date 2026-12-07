import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/app_theme_sizes.dart';
import '../../../app/theme/settings_group_theme.dart';
import '../../../app/widget/settings_group.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/scrcpy/device_capture_compatibility.dart';
import '../../../core/virtual_camera/virtual_camera_controller.dart';
import '../../apps/controller/camera_preview_controller.dart';
import 'settings_camera_preview.dart';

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
          final local = privateSettingsCameraProvider(deviceId);
          await Future.wait([
            if (ref.read(preview.exists)) ref.read(preview.notifier).stop(),
            if (ref.read(local.exists) &&
                (ref.read(local).busy || ref.read(local).textureId != null))
              ref.read(local.notifier).stop(),
          ]);
        },
        labels: {
          'title': 'AnyDeck Camera',
          'front': l10n.t('cameraFront'),
          'back': l10n.t('cameraBack'),
          'stop': l10n.t('virtualCameraStop'),
        },
      );
    }

    final colors = Theme.of(context).colorScheme;
    final extensionMessage = state.extensionMessageKey;
    final message = state.messageKey;
    final hasShareStatus =
        ownsDevice ||
        (state.supported && !state.hostCanShare) ||
        (state.error != null && !state.enabled);
    final shareHint = hasShareStatus && message != extensionMessage
        ? message
        : sdk != null && sdk < 31
        ? 'virtualCameraSdk'
        : 'virtualCameraIntro';
    final managementHint = state.managementBlocker;
    final showManagementHint =
        state.hostCanShare &&
        managementHint != null &&
        managementHint != extensionMessage;
    final actions = <Widget>[
      if (state.activation == 'needsApproval')
        TextButton(
          key: const ValueKey('virtual-camera-open-settings'),
          onPressed: state.busy ? null : controller.openSettings,
          child: Text(l10n.t('virtualCameraOpenSettings')),
        ),
      if (state.canManage) ...[
        if (!state.installed &&
            !state.registeredWithoutDevice &&
            state.activation != 'needsApproval' &&
            state.activation != 'needsReboot')
          OutlinedButton(
            onPressed: state.busy ? null : controller.activate,
            child: Text(l10n.t('virtualCameraInstall')),
          ),
        if (state.installed && state.activation == 'ready')
          TextButton(
            onPressed: state.busy ? null : controller.activate,
            child: Text(l10n.t('virtualCameraUpdate')),
          ),
        if (state.installed || state.registeredWithoutDevice)
          TextButton(
            onPressed: state.busy ? null : controller.deactivate,
            child: Text(l10n.t('virtualCameraUninstall')),
          ),
      ],
    ];

    return SettingsSectionCard(
      title: l10n.t('virtualCameraTitle'),
      children: [
        SwitchListTile.adaptive(
          key: const ValueKey('virtual-camera-enable'),
          activeTrackColor: colors.primary,
          activeThumbColor: colors.onPrimary,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 8,
          ),
          title: Text(
            l10n.t('virtualCameraEnable'),
            style: Theme.of(context).settingsRowTitle,
          ),
          subtitle: Text(
            shareHint == 'virtualCameraIntro'
                ? '${l10n.t(shareHint)}\n${l10n.t('virtualCameraLifetime')}'
                : l10n.t(shareHint),
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
          value: ownsDevice,
          onChanged: ownsDevice && !state.busy
              ? (_) => controller.disable()
              : canEnable
              ? (_) => enable(front)
              : null,
        ),
        SettingsControlRow(
          label: l10n.t('virtualCameraLens'),
          child: SegmentedButton<bool>(
            key: const ValueKey('virtual-camera-lens'),
            style: SegmentedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              shape: const RoundedRectangleBorder(
                borderRadius: AppThemeSizes.radiusMedium,
              ),
            ),
            segments: [
              ButtonSegment(value: false, label: Text(l10n.t('cameraBack'))),
              ButtonSegment(value: true, label: Text(l10n.t('cameraFront'))),
            ],
            selected: {front},
            // 已打开的私下预览会跟随镜头选择，共享期间直接切换当前系统摄像头。
            onSelectionChanged:
                online && !state.busy && (!ownsDevice || canEnable)
                ? (selected) {
                    final facing = selected.single;
                    setState(() => _front = facing);
                    if (ownsDevice) enable(facing);
                  }
                : null,
          ),
        ),
        SettingsCameraPreview(
          key: ValueKey(deviceId),
          deviceId: deviceId,
          front: front,
          shared: ownsDevice,
          canStartPrivate: online && (sdk ?? 0) >= 31,
          sharingBusy: state.busy,
        ),
        SettingsControlRow(
          label: l10n.t('virtualCameraExtension'),
          subtitle: [
            l10n.t(extensionMessage),
            if (showManagementHint) l10n.t(managementHint),
          ].join('\n'),
          child: actions.isEmpty
              ? null
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 300),
                  child: Wrap(spacing: 4, runSpacing: 4, children: actions),
                ),
        ),
        if (state.busy) const LinearProgressIndicator(),
      ],
    );
  }
}
