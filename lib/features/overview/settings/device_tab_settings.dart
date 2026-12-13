import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n/app_localizations.dart';
import '../controller/device_tabs_controller.dart';
import '../model/device_tab_layout.dart';
import '../model/platform_distribution_type.dart';
import '../widget/device_tab_editor.dart';
import '../widget/platform_version_switcher.dart';
import 'settings_item.dart';

/// 将平台名、工具名与操作别名纳入设置搜索，无设备也可配置全部平台。
SettingsItem deviceTabSettingsItem(BuildContext context) {
  final l10n = context.l10n;
  return SettingsItem(
    id: 'deviceTabs',
    category: SettingsCategory.deviceTabs,
    section: l10n.t('deviceTabsLayout'),
    title: l10n.t('deviceTabsManage'),
    description: l10n.t('deviceTabsHint'),
    keywords: {
      l10n.t('deviceTabsKeywords'),
      for (final platform in PlatformDistributionType.values) ...[
        platform.displayName,
        for (final id in DeviceTabLayout.defaultOrder(platform))
          deviceTabInfo(context, platform, id).label,
      ],
    }.join(' '),
    scrollsInternally: true,
    child: const _DeviceTabSettings(),
  );
}

/// 设置页切换编辑对象时保持当前设备和工作区的选中状态。
class _DeviceTabSettings extends ConsumerWidget {
  const _DeviceTabSettings();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final platform = ref.watch(deviceTabSettingsPlatformProvider);
    return DeviceTabEditor(
      platform: platform,
      platformSwitcher: PlatformVersionSwitcher(
        selectedPlatform: platform,
        onPlatformChanged: ref
            .read(deviceTabSettingsPlatformProvider.notifier)
            .select,
      ),
    );
  }
}
