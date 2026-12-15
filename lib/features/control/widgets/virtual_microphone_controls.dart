// 手机麦克风的系统输入开关和驱动管理，独立于本机监听。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/settings_group_theme.dart';
import '../../../app/widget/compact_switch.dart';
import '../../../app/widget/settings_group.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/scrcpy/device_capture_compatibility.dart';
import '../../../core/virtual_microphone/microphone_controller.dart';
import '../../../core/virtual_microphone/microphone_driver.dart';
import '../../../core/virtual_microphone/microphone_installer.dart';
import '../../apps/controller/device_auxiliary_controller.dart';

/// 嵌入电脑扩展设置卡片。[deviceId] 是待共享手机，未选择时仍可安装和停止共享。
class VirtualMicrophoneControls extends ConsumerStatefulWidget {
  const VirtualMicrophoneControls({super.key, required this.deviceId});
  final String? deviceId;

  @override
  ConsumerState<VirtualMicrophoneControls> createState() => _ControlsState();
}

class _ControlsState extends ConsumerState<VirtualMicrophoneControls> {
  late final AppLifecycleListener _listener;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(
      onResume: () {
        ref.invalidate(micDriverProvider);
      },
    );
  }

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final id = widget.deviceId;
    final driver = ref.watch(micDriverProvider);
    final state = ref.watch(sharedMicProvider);
    final controller = ref.read(sharedMicProvider.notifier);
    final sharing = state.id != null;
    final listening =
        id != null &&
        ref.watch(
          deviceAuxiliaryProvider((deviceId: id, microphone: true))
              .select((s) => s.active || s.busy),
        );
    final operation = ref.watch(micOperationProvider);
    final actions = ref.read(micOperationProvider.notifier);
    final locked = operation.busy || driver.isLoading;
    final ready = driver.value == MicDriver.ready && !locked;
    final update = driver.value == MicDriver.update;
    final installed =
        update ||
        driver.value == MicDriver.ready ||
        driver.value == MicDriver.restart;
    final canStart =
        ready &&
        !listening &&
        id != null &&
        ref.watch(captureHostSupportedProvider) &&
        ref.watch(deviceOnlineProvider(id)) &&
        (ref.watch(captureSdkProvider(id)).value ?? 0) >= 30;
    final hint =
        state.message ??
        (sharing
            ? 'micSharing'
            : listening
            ? 'micStopMonitor'
            : 'micShareHint');
    final status = switch (driver.value) {
      MicDriver.ready => 'micInstalled',
      MicDriver.update => 'micNewVersion',
      MicDriver.restart => 'micRestart',
      MicDriver.missing => 'micMissing',
      MicDriver.unavailable => 'micUnavailable',
      _ => driver.hasError ? 'micDriverFailed' : 'micChecking',
    };
    return Column(
      children: [
        CompactSwitchTile(
          key: const ValueKey('virtual-microphone-enable'),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 8,
          ),
          activeTrackColor: theme.colorScheme.primary,
          activeThumbColor: theme.colorScheme.onPrimary,
          title: Text(
            l10n.t('virtualCameraEnable'),
            style: theme.settingsRowTitle,
          ),
          subtitle: Text(
            l10n.t(hint).replaceAll('{device}', state.id ?? ''),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          value: sharing,
          onChanged: state.stopping
              ? null
              : sharing
              ? (_) => controller.stop()
              : canStart
              ? (_) => controller.start(id)
              : null,
        ),
        const Divider(height: 1),
        SettingsControlRow(
          label: l10n.t('micDriver'),
          subtitle: l10n.t(operation.message ?? status),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 275),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (update || driver.value == MicDriver.missing)
                  OutlinedButton(
                    onPressed: sharing || locked
                        ? null
                        : () => actions.run(
                            update ? MicAction.update : MicAction.install,
                          ),
                    child: Text(l10n.t(update ? 'micUpdate' : 'micInstall')),
                  ),
                if (installed)
                  TextButton(
                    onPressed: sharing || locked
                        ? null
                        : () => actions.run(MicAction.uninstall),
                    child: Text(l10n.t('micUninstall')),
                  ),
                IconButton(
                  tooltip: l10n.t('micRefresh'),
                  onPressed: locked ? null : actions.refresh,
                  icon: const Icon(Icons.refresh, size: 18),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
