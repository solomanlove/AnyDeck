import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widget/app_dropdown.dart';
import '../../../app/widget/device_os_logo_widget.dart';
import '../../../core/device_groups/device_group.dart';
import '../../overview/model/platform_distribution_type.dart';
import 'device_workspace_popup_menu.dart';

/// 设备工具栏和管理弹框共用的分组选择器，菜单与入口等宽。
///
/// [groups] 提供可选分组，[selectedGroupId] 为空时表示全部，[enabled] 控制交互。
/// 管理弹框设置 [inEditor]，只通过 [onSelected] 返回分组 ID。
/// 工具栏还返回空字符串（全部）及管理操作，读取失败时由 [loadFailed] 切换为重试。
class DeviceGroupSelector extends StatelessWidget {
  const DeviceGroupSelector({
    super.key,
    required this.groups,
    required this.selectedGroupId,
    required this.enabled,
    required this.onSelected,
    this.inEditor = false,
    this.loadFailed = false,
  });

  static const double _iconSize = 18;
  static const double _iconLabelGap = 10;
  static const _allGroupsIcon = Icon(
    Icons.folder_open_outlined,
    size: _iconSize,
  );

  final List<DeviceGroup> groups;
  final String? selectedGroupId;
  final bool enabled;
  final ValueChanged<String> onSelected;
  final bool inEditor;
  final bool loadFailed;

  @override
  Widget build(BuildContext context) {
    final selected = groups
        .where((group) => group.id == selectedGroupId)
        .firstOrNull;
    final label = selected?.name ?? context.l10n.t('deviceGroupAll');
    final theme = Theme.of(context);
    final menu = DeviceWorkspacePopupMenu<String>(
      buttonKey: inEditor
          ? ValueKey('deviceGroupEditor-$selectedGroupId')
          : const Key('deviceGroupFilter'),
      tooltip: context.l10n.t('deviceGroupFilter'),
      enabled: enabled,
      matchButtonWidth: true,
      // 弹框位于窗口中央，长菜单限制为约六行，短窗口给入口和底边留出空间。
      maxHeight: inEditor
          ? (MediaQuery.sizeOf(context).height * .45).clamp(0.0, 240.0)
          : null,
      onSelected: onSelected,
      itemBuilder: (context) => [
        if (!inEditor)
          _menuItem(
            context,
            key: const Key('deviceGroupOption-all'),
            value: '',
            selected: selected == null,
            icon: _allGroupsIcon,
            label: context.l10n.t('deviceGroupAll'),
          ),
        for (final group in groups)
          _menuItem(
            context,
            key: ValueKey('deviceGroupOption-${group.id}'),
            value: group.id,
            selected: group.id == selectedGroupId,
            icon: _groupIcon(group.platform),
            label: group.name,
            ellipsize: !group.isBuiltIn,
          ),
        if (!inEditor) ...[
          const PopupMenuDivider(
            height: AppThemeSizes.borderWidth,
            indent: 6,
            endIndent: 6,
          ),
          if (loadFailed)
            _menuItem(
              context,
              key: const Key('deviceGroupRetry'),
              value: '__retry',
              icon: const Icon(Icons.refresh, size: 18),
              label: context.l10n.t('deviceGroupRetry'),
            )
          else
            _menuItem(
              context,
              key: const Key('deviceGroupManage'),
              value: '__manage',
              icon: const Icon(Icons.settings_outlined, size: 18),
              label: context.l10n.t('deviceGroupManage'),
            ),
        ],
      ],
      child: Container(
        constraints: BoxConstraints(minHeight: inEditor ? 40 : 36),
        // 将原描边所占的 1 px 保留在图文内边距内。
        padding: inEditor
            ? const EdgeInsets.symmetric(horizontal: 12, vertical: 8)
            : const EdgeInsets.all(8 + AppThemeSizes.borderWidth),
        child: Row(
          children: [
            _leadingIcon(
              selected == null ? _allGroupsIcon : _groupIcon(selected.platform),
              theme.colorScheme.onSurface,
            ),
            const SizedBox(width: _iconLabelGap),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: inEditor
                    ? theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                      )
                    : theme.textTheme.bodySmall?.copyWith(fontSize: 12),
              ),
            ),
            Icon(Icons.expand_more, size: inEditor ? 18 : 16),
          ],
        ),
      ),
    );
    return AppDropdownSurface(
      color: theme.appColors.panelSurface,
      borderColor: theme.colorScheme.outlineVariant,
      child: menu,
    );
  }

  /// 平台组复用公共 Logo，自定义分组沿用文件夹语义。
  Widget _groupIcon(DeviceGroupPlatform? platform) => switch (platform) {
    DeviceGroupPlatform.android => buildPlatformIcon(
      PlatformDistributionType.android,
      size: _iconSize,
    ),
    DeviceGroupPlatform.harmony => buildPlatformIcon(
      PlatformDistributionType.harmony,
      size: _iconSize,
    ),
    DeviceGroupPlatform.ios => buildPlatformIcon(
      PlatformDistributionType.ios,
      size: _iconSize,
    ),
    null => const Icon(Icons.folder_outlined, size: _iconSize),
  };

  /// 按钮和菜单项共用图标占位，保证平台 Logo 与文字的间距一致。
  Widget _leadingIcon(Widget icon, Color color) => IconTheme(
    data: IconThemeData(color: color),
    child: SizedBox.square(dimension: _iconSize, child: icon),
  );

  /// 图标与文字统一对齐，勾选标记置右，避免默认 Checked 菜单的额外留白。
  PopupMenuItem<String> _menuItem(
    BuildContext context, {
    required Key key,
    required String value,
    required Widget icon,
    required String label,
    bool? selected,
    bool ellipsize = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return PopupMenuItem<String>(
      key: key,
      value: value,
      height: 40,
      padding: EdgeInsets.symmetric(
        horizontal: inEditor ? 12 : 16,
        vertical: 8,
      ),
      child: Semantics(
        selected: selected,
        child: Row(
          children: [
            _leadingIcon(icon, scheme.onSurface),
            const SizedBox(width: _iconLabelGap),
            Expanded(
              child: Text(
                label,
                maxLines: ellipsize ? 1 : null,
                overflow: ellipsize ? TextOverflow.ellipsis : TextOverflow.clip,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.normal,
                  height: 1.4,
                  color: scheme.onSurface,
                ),
              ),
            ),
            if (selected != null) ...[
              const SizedBox(width: 8),
              SizedBox(
                width: 16,
                child: selected
                    ? Icon(Icons.check, size: 16, color: scheme.onSurface)
                    : null,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
