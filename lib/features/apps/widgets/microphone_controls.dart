import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/widget/settings_group.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/scrcpy/device_capture_compatibility.dart';
import '../../../core/virtual_microphone/microphone_controller.dart';
import '../controller/device_auxiliary_controller.dart';
import 'capture_compatibility_view.dart';

/// 电脑扩展设置中的手机麦克风采集与本机监听，可独立于摄像头使用。
/// deviceId 为目标 ADB serial，移除组件后释放音频采集和电脑播放器。
class MicrophoneControls extends ConsumerWidget {
  const MicrophoneControls({super.key, required this.deviceId});
  final String deviceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (deviceId: deviceId, microphone: true);
    final state = ref.watch(deviceAuxiliaryProvider(key));
    final controller = ref.read(deviceAuxiliaryProvider(key).notifier);
    final sdk = ref.watch(captureSdkProvider(deviceId)).value;
    final supported =
        ref.watch(captureHostSupportedProvider) && (sdk ?? 0) >= 30;
    final sharing = ref.watch(sharedMicProvider.select((s) => s.id == deviceId));
    final online = ref.watch(deviceOnlineProvider(deviceId));
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final capturing = state.active || state.busy;
    final compatibility = CaptureCompatibilityView(
      deviceId: deviceId,
      kind: 'microphone',
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsControlRow(
          label: l10n.t('desktopMicMonitor'),
          subtitle: l10n.t('desktopMicrophoneLifetime'),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 270),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (capturing)
                  OutlinedButton.icon(
                    onPressed: state.messageKey == 'auxStopping'
                        ? null
                        : controller.stop,
                    icon: const Icon(Icons.stop_outlined),
                    label: Text(l10n.t('microphoneStop')),
                  )
                else
                  FilledButton.tonalIcon(
                    onPressed: online && supported && !sharing
                        ? controller.start
                        : null,
                    icon: const Icon(Icons.mic_outlined),
                    label: Text(l10n.t('microphoneStart')),
                  ),
                if (state.active)
                  TextButton.icon(
                    onPressed: state.busy ? null : controller.toggleMute,
                    icon: Icon(
                      state.muted
                          ? Icons.volume_off_outlined
                          : Icons.volume_up_outlined,
                    ),
                    label: Text(
                      l10n.t(
                        state.muted ? 'microphoneUnmute' : 'microphoneMute',
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (capturing || state.failed)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Text(
              l10n.t(state.messageKey),
              style: theme.textTheme.bodySmall?.copyWith(
                color: state.failed
                    ? theme.colorScheme.error
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        if (state.busy) const LinearProgressIndicator(),
        const Divider(height: 1),
        // 版本不足时直接显示原因，支持的设备可按需展开详细说明。
        if (!supported)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            child: compatibility,
          )
        else
          ExpansionTile(
            dense: true,
            shape: const Border(),
            collapsedShape: const Border(),
            tilePadding: const EdgeInsets.symmetric(horizontal: 20),
            childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            title: Text(
              l10n.t('desktopCompatibility'),
              style: theme.textTheme.bodySmall,
            ),
            children: [compatibility],
          ),
      ],
    );
  }
}
