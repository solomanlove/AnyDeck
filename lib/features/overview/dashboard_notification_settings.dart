part of '../dashboard_screen.dart';

/// 桌面主面板设置页：本地通知与消息设置卡片组件扩展。
extension _SettingsTabNotificationSection on _SettingsTab {
  Widget _buildNotificationSectionCard(
    BuildContext context,
    WidgetRef ref,
    Color primary,
  ) {
    final settings = ref.watch(appSettingsProvider);
    final controller = ref.read(appSettingsProvider.notifier);
    final bridge = ref.read(macNotificationBridgeProvider);

    Future<void> changeNotification(
      DeviceGroupPlatform platform,
      bool enabled,
    ) async {
      if (enabled && (Platform.isMacOS || Platform.isWindows)) {
        final status = await bridge.getAuthorizationStatus();
        if (status == 'notDetermined') {
          final granted = await bridge.requestAuthorization();
          if (!granted && context.mounted) {
            _showNotificationPermissionNotice(context, bridge);
          }
        } else if (status == 'denied' && context.mounted) {
          _showNotificationPermissionNotice(context, bridge);
        }
      }
      try {
        await controller.setDeviceConnectNotification(platform, enabled);
      } catch (_) {
        if (context.mounted) {
          AppToast.show(
            context,
            context.l10n.t('connectionNotificationSaveFailed'),
            isError: true,
          );
        }
      }
    }

    // 复用平台图标和紧凑开关，独立控制各平台的连接提醒。
    Widget platformSwitch(DeviceGroupPlatform platform) {
      final icon = switch (platform) {
        DeviceGroupPlatform.android => PlatformDistributionType.android,
        DeviceGroupPlatform.harmony => PlatformDistributionType.harmony,
        DeviceGroupPlatform.ios => PlatformDistributionType.ios,
      };
      return MergeSemantics(
        child: Row(
          children: [
            buildPlatformIcon(icon, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                context.l10n.t('startPlatform_${platform.name}'),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            CupertinoSwitch(
              key: ValueKey('connection-notification-${platform.name}'),
              activeTrackColor: primary,
              value: settings.connectionNotificationPlatforms.contains(platform),
              onChanged: (enabled) => changeNotification(platform, enabled),
            ).compactSwitch(),
          ],
        ),
      );
    }

    return _buildSectionCard(
      context,
      title: context.l10n.t('settingsNotifications'),
      children: [
        // 1. 设备连接通知按平台分别控制
        _buildSettingRow(
          context,
          label: context.l10n.t('deviceConnectNotification'),
          subtitle: context.l10n.t('deviceConnectNotificationDesc'),
          child: SizedBox(
            width: 190,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: DeviceGroupPlatform.values.map(platformSwitch).toList(),
            ),
          ),
        ),

        // 2. 消息通知正文预览
        _buildSettingRow(
          context,
          label: context.l10n.t('notificationBodyPreview'),
          subtitle: context.l10n.t('notificationBodyPreviewDesc'),
          child: CupertinoSwitch(
            activeTrackColor: Theme.of(context).colorScheme.primary,
            value: settings.notificationBodyPreview,
            onChanged: (val) => controller.setNotificationBodyPreview(val),
          ).compactSwitch(),
        ),

        // 3. 系统级通知权限状态与快捷引导
        _buildSettingRow(
          context,
          label: context.l10n.t('notificationPermission'),
          subtitle: context.l10n.t('notificationPermissionDesc'),
          child: FutureBuilder<String>(
            future: bridge.getAuthorizationStatus(),
            builder: (context, snapshot) {
              final status = snapshot.data ?? 'notDetermined';
              if (status == 'authorized') {
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      CupertinoIcons.checkmark_circle_fill,
                      color: Color(0xFF34C759),
                      size: 16,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      context.l10n.t('notificationPermissionGranted'),
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF34C759),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                );
              }

              final isDenied = status == 'denied';
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isDenied
                        ? CupertinoIcons.exclamationmark_circle
                        : CupertinoIcons.question_circle,
                    color: isDenied ? Colors.orange : Colors.grey,
                    size: 16,
                  ),
                  const SizedBox(width: 8),
                  _buildTextActionButton(
                    context: context,
                    text: isDenied
                        ? context.l10n.t('openSystemSettings')
                        : context.l10n.t('requestPermission'),
                    onTap: () async {
                      if (isDenied) {
                        await bridge.openNotificationSettings();
                      } else {
                        final granted = await bridge.requestAuthorization();
                        if (!granted && context.mounted) {
                          _showNotificationPermissionNotice(context, bridge);
                        }
                      }
                    },
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  void _showNotificationPermissionNotice(
    BuildContext context,
    MacNotificationBridge bridge,
  ) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.l10n.t('notificationPermissionDenied')),
        action: SnackBarAction(
          label: context.l10n.t('openSystemSettings'),
          textColor: Theme.of(context).colorScheme.primary,
          onPressed: () => bridge.openNotificationSettings(),
        ),
        duration: const Duration(seconds: 5),
      ),
    );
  }
}
