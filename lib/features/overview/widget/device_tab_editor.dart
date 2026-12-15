import 'package:any_deck/app/widget/compact_switch.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/app_navigation_icons.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/settings_group_theme.dart';
import '../../../app/widget/app_toast.dart';
import '../controller/device_tabs_controller.dart';
import '../model/device_tab_layout.dart';
import '../model/platform_distribution_type.dart';

/// 侧栏、设置和弹窗共用一套图标与名称，iOS 只显示截图入口。
({IconData icon, String label}) deviceTabInfo(
  BuildContext context,
  PlatformDistributionType platform,
  int id,
) {
  final (icon, key) = switch (id) {
    0 => (AppNavigationIcons.overview, 'overview'),
    1 => (AppNavigationIcons.control, 'control'),
    2 => (AppNavigationIcons.apps, 'apps'),
    6 => (AppNavigationIcons.processes, 'processes'),
    3 => (AppNavigationIcons.files, 'files'),
    4 => (AppNavigationIcons.logs, 'logcat'),
    9 => (
      AppNavigationIcons.capture,
      platform == PlatformDistributionType.ios
          ? 'screenshot'
          : 'screenshotRecord',
    ),
    7 => (AppNavigationIcons.web, 'webpages'),
    5 => (AppNavigationIcons.terminal, 'terminal'),
    10 => (AppNavigationIcons.performance, 'performance'),
    11 => (AppNavigationIcons.network, 'network'),
    15 => (CupertinoIcons.chat_bubble_2, 'messages'),
    _ => throw ArgumentError.value(id),
  };
  return (icon: icon, label: context.l10n.t(key));
}

/// 各入口统一提示写盘失败，连续编辑时不打断操作。
Future<void> saveDeviceTabs(BuildContext context, Future<bool> write) async {
  if (!await write && context.mounted) {
    AppToast.show(
      context,
      context.l10n.t('deviceTabsSaveFailed'),
      isError: true,
    );
  }
}

/// 拖起时沿用导航圆角，使用当前主题的面板底色和主色描边。
Widget deviceTabDragProxy(
  Widget child,
  int index,
  Animation<double> animation,
) {
  return Builder(
    builder: (context) {
      final theme = Theme.of(context);
      return Material(
        elevation: 5,
        color: theme.appColors.panelSurface,
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: AppThemeSizes.radiusNavigation,
          side: BorderSide(color: theme.colorScheme.primary),
        ),
        child: child,
      );
    },
  );
}

/// 手机管理标签页编辑器，直接放入有界的设置内容区或 Dialog。
///
/// [platform] 决定读写哪一套布局；设置页传入 [platformSwitcher] 提供跨平台编辑，
/// 设备工作区省略该参数，只调整当前平台。列表包含隐藏项，拖放时可自动滚动。
class DeviceTabEditor extends ConsumerWidget {
  const DeviceTabEditor({
    super.key,
    required this.platform,
    this.platformSwitcher,
  });

  final PlatformDistributionType platform;
  final Widget? platformSwitcher;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = ref.watch(deviceTabsProvider(platform));
    final controller = ref.read(deviceTabsProvider(platform).notifier);
    final theme = Theme.of(context);
    final header = _buildHeader(context, layout, controller);
    return Container(
      decoration: platformSwitcher == null
          ? null
          : theme.settingsCardDecoration,
      clipBehavior: platformSwitcher == null ? Clip.none : Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // 常用尺寸固定平台和批量操作；特窄、矮窗或大字号时让整个编辑区一起滚动。
            final pinHeader =
                constraints.maxHeight >= 320 &&
                constraints.maxWidth >= 420 &&
                MediaQuery.textScalerOf(context).scale(14) <= 18;
            final list = ReorderableListView.builder(
              key: ValueKey('device-tabs-${platform.id}'),
              primary: false,
              shrinkWrap: true,
              buildDefaultDragHandles: false,
              proxyDecorator: deviceTabDragProxy,
              header: pinHeader ? null : header,
              itemCount: layout.order.length,
              onReorderItem: (from, to) =>
                  saveDeviceTabs(context, controller.reorder(from, to)),
              itemBuilder: (context, index) {
                final id = layout.order[index];
                final info = deviceTabInfo(context, platform, id);
                final visible = !layout.hidden.contains(id);
                return _DeviceTabRow(
                  key: ValueKey('device-tab-row-$id'),
                  index: index,
                  icon: info.icon,
                  label: info.label,
                  visible: visible,
                  onChanged: visible && !layout.canHide(id)
                      ? null
                      : (show) => saveDeviceTabs(
                          context,
                          controller.setVisible(id, show),
                        ),
                );
              },
            );
            if (!pinHeader) return list;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                header,
                Flexible(child: list),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    DeviceTabLayout layout,
    DeviceTabsController controller,
  ) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final count = l10n
        .t('deviceTabsVisible')
        .replaceAll('{count}', '${layout.visibleCount}')
        .replaceAll('{total}', '${layout.order.length}');
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 10, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 16,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ?platformSwitcher,
                  Text(count, style: theme.settingsRowTitle),
                ],
              ),
              Wrap(
                children: [
                  TextButton.icon(
                    onPressed: layout.hidden.isEmpty
                        ? null
                        : () => saveDeviceTabs(context, controller.showAll()),
                    icon: const Icon(Icons.visibility_outlined, size: 16),
                    label: Text(l10n.t('deviceTabsShowAll')),
                  ),
                  TextButton.icon(
                    onPressed: layout.isDefault
                        ? null
                        : () => saveDeviceTabs(context, controller.reset()),
                    icon: const Icon(Icons.restart_alt, size: 17),
                    label: Text(l10n.t('deviceTabsReset')),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            l10n.t('deviceTabsHint'),
            style: theme.settingsRowSubtitle.copyWith(
              color: theme.appColors.mutedForeground,
            ),
          ),
        ],
      ),
    );
  }
}

/// 拖动区与开关分开，最后一个显示项的开关禁用并解释原因。
class _DeviceTabRow extends StatelessWidget {
  const _DeviceTabRow({
    super.key,
    required this.index,
    required this.icon,
    required this.label,
    required this.visible,
    required this.onChanged,
  });

  final int index;
  final IconData icon;
  final String label;
  final bool visible;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = visible
        ? theme.navigationForeground
        : theme.appColors.mutedForeground;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: theme.settingsRowDivider)),
      ),
      child: Padding(
        padding: const EdgeInsets.only(left: 6, right: 18),
        child: Row(
          children: [
            Expanded(
              child: ReorderableDragStartListener(
                index: index,
                child: MouseRegion(
                  cursor: SystemMouseCursors.grab,
                  child: Container(
                    color: Colors.transparent,
                    constraints: const BoxConstraints(minHeight: 48),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Tooltip(
                          message: context.l10n.t('deviceTabsDrag'),
                          child: SizedBox(
                            width: 40,
                            child: Icon(
                              Icons.drag_indicator,
                              size: 18,
                              color: theme.appColors.faintForeground,
                            ),
                          ),
                        ),
                        Icon(icon, size: 19, color: color),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            label,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: visible
                                  ? theme.colorScheme.onSurface
                                  : color,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Tooltip(
              message: onChanged == null
                  ? context.l10n.t('deviceTabsLast')
                  : label,
              child: Semantics(
                label: label,
                child: CupertinoSwitch(
                  activeTrackColor: theme.colorScheme.primary,
                  value: visible,
                  onChanged: onChanged,
                ).compactSwitch(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
