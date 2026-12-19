import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widget/app_dropdown.dart';
import '../../../app/widget/settings_group.dart';
import '../../../core/scrcpy/device_capture_compatibility.dart';
import '../../../core/virtual_camera/virtual_camera_controller.dart';
import '../../harmony_share/widgets/harmony_bluetooth_send_panel.dart';
import '../../apps/widgets/device_clipboard_view.dart';
import '../../apps/widgets/microphone_controls.dart';
import '../../control/controller/virtual_camera_source.dart';
import '../../control/widgets/virtual_camera_controls.dart';
import '../../control/widgets/virtual_microphone_controls.dart';
import '../../devices/model/device_list_presentation.dart';
import '../../devices/widgets/device_status_avatar.dart';
import '../../devices/widgets/device_tag_badge.dart';
import '../../devices/widgets/device_workspace_popup_menu.dart';
import 'settings_item.dart';

/// 将两个手机功能及常用操作加入设置搜索，进入分类后才订阅设备状态。
SettingsItem desktopExtensionSettingsItem(BuildContext context, {bool phoneToolsOnly = false}) {
  final l10n = context.l10n;
  return SettingsItem(
    id: 'desktopExtensions',
    category: SettingsCategory.desktopExtensions,
    section: l10n.t('settingsDesktopExtensions'),
    title: l10n.t('settingsDesktopExtensions'),
    standalone: true,
    searchLabels: [
      for (final key in phoneToolsOnly ? [
        'virtualCameraTitle',
        'virtualCameraPreviewTitle',
        if (!Platform.isLinux) 'micShareHint',
        'desktopPhoneMicrophone',
        'microphoneStart',
        'microphoneMute',
        'clipboardTitle',
        'clipboardStart',
        if (!Platform.isLinux) 'shareBluetoothTitle',
      ] : const [
        'virtualCameraTitle',
        'desktopPhoneMicrophone',
        'virtualCameraInstall',
        'virtualCameraEnable',
        'virtualCameraPreviewTitle',
        'cameraBack',
        'cameraFront',
        'micInstall',
        'micUpdate',
        'micUninstall',
        'micShareHint',
        'microphoneStart',
        'microphoneMute',
      ])
        l10n.t(key),
    ],
    keywords: phoneToolsOnly ? 'Android' : 'Android AnyDeck Camera ${l10n.t('virtualCameraIntro')}',
    child: DesktopExtensionSettings(phoneToolsOnly: phoneToolsOnly),
  );
}

/// 设置中的手机摄像头与麦克风共享及监听，共用设备选择器。
/// 直接嵌入设置卡片即可，选择设备只决定操作对象，采集由用户手动开启。
class DesktopExtensionSettings extends ConsumerWidget {
  const DesktopExtensionSettings({super.key, this.phoneToolsOnly = false});

  /// 使用手机采集工具的设置目录，系统共享和蓝牙按宿主能力展示。
  final bool phoneToolsOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final phones = ref.watch(cameraPhonesProvider);
    final sharing = ref.watch(
      virtualCameraProvider.select(
        (state) => state.enabled ? state.deviceId : null,
      ),
    );
    final choices = <String, _SourceDevice>{
      for (final device in phones.values)
        device.id: (
          name: device.displayName,
          detail: device.displayName == device.id ? null : device.id,
          tag: l10n.t(DeviceListPresentation.androidSourceLabelKey(device)),
        ),
    };
    // 已共享的手机即使掉线也保留在列表中，仍可关闭原生共享。
    if (sharing != null && sharing.isNotEmpty) {
      choices.putIfAbsent(
        sharing,
        () => (name: sharing, detail: l10n.t('deviceOffline'), tag: null),
      );
    }
    final deviceId = ref.watch(settingsCameraDeviceProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 20,
      children: [
        SettingsSectionCard(
          title: l10n.t('desktopSourceDevice'),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: _SourceDeviceSelector(
                choices: choices,
                deviceId: deviceId,
                onSelected: (value) {
                  ref.read(virtualCameraSourceProvider.notifier).select((
                    deviceId: value,
                    front: ref.read(cameraFrontProvider(value)),
                  ));
                },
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
                      .replaceAll(
                        '{device}',
                        choices[sharing]?.label ?? sharing,
                      ),
                ),
              ),
          ],
        ),
        VirtualCameraControls(
          key: ValueKey(deviceId),
          deviceId: deviceId,
          deviceName: deviceId == null
              ? null
              : cameraPhoneName(phones, deviceId),
        ),
        SettingsSectionCard(
          title: l10n.t('desktopPhoneMicrophone'),
          children: [
            if (!Platform.isLinux && ref.watch(captureHostSupportedProvider))
              VirtualMicrophoneControls(deviceId: deviceId),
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
        if (phoneToolsOnly && !Platform.isLinux) const HarmonyBluetoothSendPanel(),
        if (phoneToolsOnly && deviceId != null)
          SettingsSectionCard(
            title: l10n.t('clipboardTitle'),
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: DeviceClipboardView(
                  key: ValueKey(deviceId),
                  deviceId: deviceId,
                  historyHeight: 240,
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// 型号和连接标识分层显示，提示与共享说明仍使用完整名称。
typedef _SourceDevice = ({String name, String? detail, String? tag});

extension on _SourceDevice {
  String get label => detail == null ? name : '$name · $detail';
}

/// 触发按钮与菜单共用图文布局，避免前缀图标挤压弹层宽度。
class _SourceDeviceSelector extends StatelessWidget {
  const _SourceDeviceSelector({
    required this.choices,
    required this.deviceId,
    required this.onSelected,
  });

  final Map<String, _SourceDevice> choices;
  final String? deviceId;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final current = choices[deviceId];
    final hint = context.l10n.t(
      choices.isEmpty ? 'desktopConnectAndroid' : 'selectDevice',
    );

    Widget row(String? id, {bool button = false, bool checked = false}) {
      final device = choices[id];
      final muted = scheme.onSurfaceVariant;
      return Row(
        spacing: 10,
        children: [
          if (id != null && device != null)
            Consumer(
              builder: (context, ref, _) => DeviceStatusAvatar(
                device: ref.watch(cameraPhoneAvatarProvider(id)),
                size: 24,
                cacheOnly: true,
                showTooltip: false,
                showStatusDot: false,
              ),
            )
          else
            Icon(Icons.smartphone_outlined, size: 24, color: muted),
          Expanded(
            child: Text.rich(
              TextSpan(
                text: device?.name ?? hint,
                children: [
                  if (device?.detail case final detail?)
                    TextSpan(
                      text: ' · $detail',
                      style: TextStyle(
                        color: muted,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: checked ? FontWeight.w600 : FontWeight.w500,
                color: device == null ? muted : scheme.onSurface,
              ),
            ),
          ),
          // 为通道标签和勾选图标保留空间，长型号或 mDNS 名称只在文字区省略。
          if (device?.tag case final tag?) DeviceTagBadge(tag: tag),
          if (button)
            Icon(Icons.keyboard_arrow_down_rounded, size: 20, color: muted)
          else if (checked)
            Icon(Icons.check, size: 18, color: scheme.primary)
          else
            const SizedBox(width: 18),
        ],
      );
    }

    return AppDropdownSurface(
      color: theme.appColors.panelSurface,
      borderColor: scheme.outlineVariant,
      child: DeviceWorkspacePopupMenu<String>(
        buttonKey: const ValueKey('desktop-extension-device'),
        enabled: choices.isNotEmpty,
        tooltip: current?.label ?? hint,
        matchButtonWidth: true,
        onSelected: onSelected,
        itemBuilder: (_) => [
          for (final entry in choices.entries)
            PopupMenuItem(
              value: entry.key,
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Tooltip(
                message: entry.value.label,
                excludeFromSemantics: true,
                child: row(entry.key, checked: entry.key == deviceId),
              ),
            ),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: row(deviceId, button: true),
        ),
      ),
    );
  }
}
