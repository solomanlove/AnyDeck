import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/widget/app_dropdown.dart';
import '../../../app/widget/settings_group.dart';
import '../../../core/adb/discovered_device.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/virtual_camera/virtual_camera_controller.dart';
import '../../apps/widgets/microphone_controls.dart';
import '../../control/widgets/virtual_camera_controls.dart';
import 'settings_item.dart';

/// 将两个手机功能及常用操作加入设置搜索，进入分类后才订阅设备状态。
SettingsItem desktopExtensionSettingsItem(BuildContext context) {
  final l10n = context.l10n;
  return SettingsItem(
    id: 'desktopExtensions',
    category: SettingsCategory.desktopExtensions,
    section: l10n.t('settingsDesktopExtensions'),
    title: l10n.t('settingsDesktopExtensions'),
    standalone: true,
    searchLabels: [
      for (final key in const [
        'virtualCameraTitle',
        'desktopPhoneMicrophone',
        'virtualCameraInstall',
        'virtualCameraEnable',
        'virtualCameraPreviewTitle',
        'cameraBack',
        'cameraFront',
        'microphoneStart',
        'microphoneMute',
      ])
        l10n.t(key),
    ],
    keywords: 'Android AnyDeck Camera ${l10n.t('virtualCameraIntro')}',
    child: const DesktopExtensionSettings(),
  );
}

/// 设置中的手机摄像头与本机麦克风监听，共用设备选择器。
/// 直接嵌入设置卡片即可，选择设备只决定操作对象，采集由用户手动开启。
class DesktopExtensionSettings extends ConsumerStatefulWidget {
  const DesktopExtensionSettings({super.key});

  @override
  ConsumerState<DesktopExtensionSettings> createState() =>
      _DesktopExtensionSettingsState();
}

class _DesktopExtensionSettingsState
    extends ConsumerState<DesktopExtensionSettings> {
  String? _selection;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final devices = ref.watch(discoveredDevicesProvider).value ?? const [];
    final sharing = ref.watch(
      virtualCameraProvider.select(
        (state) => state.enabled ? state.deviceId : null,
      ),
    );
    final current = ref.watch(
      selectedDeviceProvider.select((device) => device?.id),
    );
    final choices = {
      for (final device in devices)
        if (device.isOnline &&
            !device.isIos &&
            !device.isHarmony &&
            DiscoveredDevice.hasUsableId(device.id))
          device.id: device.displayName == device.id
              ? device.id
              : '${device.displayName} · ${device.id}',
    };
    // 已共享的手机即使掉线也保留在列表中，仍可关闭原生共享。
    if (sharing != null && sharing.isNotEmpty) {
      choices.putIfAbsent(
        sharing,
        () => '$sharing · ${l10n.t('deviceOffline')}',
      );
    }
    final deviceId = [
      _selection,
      sharing,
      current,
      choices.keys.singleOrNull,
    ].whereType<String>().where(choices.containsKey).firstOrNull;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 20,
      children: [
        SettingsSectionCard(
          title: l10n.t('desktopSourceDevice'),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: AppDropdownFormField<String>(
                key: ValueKey('desktop-extension-device-${deviceId ?? ''}'),
                initialValue: deviceId,
                isExpanded: true,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.smartphone_outlined, size: 18),
                  isDense: true,
                ),
                hint: Text(
                  l10n.t(
                    choices.isEmpty ? 'desktopConnectAndroid' : 'selectDevice',
                  ),
                ),
                items: [
                  for (final entry in choices.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: choices.isEmpty
                    ? null
                    : (value) => setState(() => _selection = value),
              ),
            ),
            if (sharing != null && sharing != deviceId)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                child: Text(
                  l10n
                      .t('desktopSharedCamera')
                      .replaceAll('{device}', choices[sharing] ?? sharing),
                ),
              ),
          ],
        ),
        VirtualCameraControls(key: ValueKey(deviceId), deviceId: deviceId),
        SettingsSectionCard(
          title: l10n.t('desktopPhoneMicrophone'),
          children: [
            if (deviceId != null)
              MicrophoneControls(deviceId: deviceId)
            else
              SettingsControlRow(
                label: l10n.t('desktopMicMonitor'),
                subtitle: l10n.t('desktopMicrophoneLifetime'),
                child: FilledButton.tonalIcon(
                  onPressed: null,
                  icon: const Icon(Icons.mic_outlined),
                  label: Text(l10n.t('microphoneStart')),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
