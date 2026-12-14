import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widget/device_os_logo_widget.dart';
import '../controller/device_tabs_controller.dart';
import '../model/device_tab_layout.dart';
import '../model/platform_distribution_type.dart';
import 'device_tab_editor.dart';

/// 从设备工作区就地编辑当前平台，即时保存，关闭时无需二次确认。
Future<void> showDeviceTabDialog(
  BuildContext context,
  PlatformDistributionType platform,
) => showDialog<void>(
  context: context,
  builder: (context) {
    final theme = Theme.of(context);
    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      constraints: const BoxConstraints(maxWidth: 480),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 10, 8),
            child: Row(
              children: [
                buildPlatformIcon(platform, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${platform.displayName} · ${context.l10n.t('deviceTabsTitle')}',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: context.l10n.t('close'),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close, size: 20),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: theme.appColors.softDivider),
          Flexible(child: DeviceTabEditor(platform: platform)),
        ],
      ),
    );
  },
);

enum _TabAction { hide, manage }

/// 右键只作用于按下的标签，不改变当前选择。最后一个标签仍可打开管理入口。
Future<void> showDeviceTabMenu(
  BuildContext context,
  WidgetRef ref,
  DeviceTabLayout layout,
  int id,
  Offset position,
) async {
  final overlay =
      Overlay.of(context, rootOverlay: true).context.findRenderObject()
          as RenderBox;
  final theme = Theme.of(context);
  final canHide = layout.canHide(id);
  final result = await showMenu<_TabAction>(
    context: context,
    useRootNavigator: true,
    position: RelativeRect.fromSize(
      overlay.globalToLocal(position) & Size.zero,
      overlay.size,
    ),
    color: theme.appColors.panelSurface,
    surfaceTintColor: Colors.transparent,
    clipBehavior: Clip.antiAlias,
    menuPadding: EdgeInsets.zero,
    shape: RoundedRectangleBorder(
      borderRadius: AppThemeSizes.radiusLarge,
      side: BorderSide(color: theme.colorScheme.outlineVariant),
    ),
    items: [
      for (final (action, icon, label) in [
        (
          _TabAction.hide,
          Icons.visibility_off_outlined,
          canHide ? 'deviceTabsHide' : 'deviceTabsLast',
        ),
        (_TabAction.manage, Icons.tune_rounded, 'deviceTabsManage'),
      ])
        PopupMenuItem(
          value: action,
          enabled: action != _TabAction.hide || canHide,
          height: 40,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18),
              const SizedBox(width: 10),
              Flexible(child: Text(context.l10n.t(label))),
            ],
          ),
        ),
    ],
  );
  if (!context.mounted) return;
  if (result == _TabAction.manage) {
    await showDeviceTabDialog(context, layout.platform);
  } else if (result == _TabAction.hide) {
    final controller = ref.read(deviceTabsProvider(layout.platform).notifier);
    await saveDeviceTabs(context, controller.setVisible(id, false));
  }
}
