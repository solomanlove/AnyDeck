part of '../dashboard_screen.dart';

// 导航项、折叠菜单与按钮样式共享，保持宽窄侧边栏交互一致。

class _RailToolItem {
  const _RailToolItem({
    required this.tabIndex,
    required this.icon,
    required this.label,
    this.count = 0,
  });

  final int tabIndex;
  final IconData icon;
  final String label;
  final int count;
}

class _RailMoreButton extends StatelessWidget {
  const _RailMoreButton({
    required this.tools,
    required this.hasSelectedDevice,
    required this.selectedTool,
    required this.isToolEnabled,
    required this.onSelected,
    required this.isNarrow,
    this.topWidth,
  });

  final List<_RailToolItem> tools;
  final bool hasSelectedDevice;
  final int selectedTool;
  final bool Function(int) isToolEnabled;
  final ValueChanged<int> onSelected;
  final bool isNarrow;
  final double? topWidth;

  static const double _verticalPadding = 2;
  static const double slotHeight =
      AppThemeSizes.navigationItemHeight + 2 * _verticalPadding;
  static const double _menuIconSize = 20;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final onTop = topWidth != null;
    final selected = (hasSelectedDevice || onTop) &&
        tools.any((tool) => tool.tabIndex == selectedTool);

    // 仅有不可用工具时禁用「更多功能」，避免离线设备进入无效页面。
    final anyEnabled = tools.any((tool) => isToolEnabled(tool.tabIndex));

    final defaultColor = theme.navigationForeground;
    final disabledColor = theme.navigationDisabledForeground;
    final color = !anyEnabled
        ? disabledColor
        : (selected ? theme.colorScheme.primary : defaultColor);
    final moreIcon = Icon(
      CupertinoIcons.ellipsis,
      size: onTop
          ? _TopNavigationButton.iconSize
          : AppThemeSizes.navigationIconSize,
      color: color,
    );

    final activeBgColor = theme.navigationSelectedBackground;

    final popupBgColor = isDark ? const Color(0xff1e222b) : const Color(0xfff5f6f8);
    final popupBorderColor = isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xffeceef1);

    if (isNarrow) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: _verticalPadding),
        child: Center(
          child: PopupMenuButton<int>(
            menuPadding: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            tooltip: context.l10n.t('moreTools'),
            onSelected: anyEnabled ? onSelected : null,
            enabled: anyEnabled,
            offset: const Offset(66, 0),
            color: popupBgColor,
            elevation: 3,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: popupBorderColor, width: 1),
            ),
            constraints: const BoxConstraints(minWidth: 68, maxWidth: 68),
            itemBuilder: (context) => [
              for (final tool in tools)
                PopupMenuItem<int>(
                  value: tool.tabIndex,
                  enabled: isToolEnabled(tool.tabIndex),
                  padding: EdgeInsets.zero,
                  height: 52,
                  child: Center(
                    child: Icon(
                      tool.icon,
                      size: _menuIconSize,
                      color: tool.tabIndex == selectedTool
                          ? theme.colorScheme.primary
                          : (isToolEnabled(tool.tabIndex) ? defaultColor : disabledColor),
                    ),
                  ),
                ),
            ],
            child: Container(
              width: AppThemeSizes.navigationItemHeight,
              height: AppThemeSizes.navigationItemHeight,
              decoration: BoxDecoration(
                color: selected
                    ? activeBgColor
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: moreIcon,
            ),
          ),
        ),
      );
    } else {
      return Padding(
        padding: onTop
            ? const EdgeInsets.symmetric(vertical: 4)
            : const EdgeInsets.symmetric(
                vertical: _verticalPadding,
                horizontal: 12,
              ),
        child: PopupMenuButton<int>(
          menuPadding: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          tooltip: context.l10n.t('moreTools'),
          onSelected: anyEnabled ? onSelected : null,
          enabled: anyEnabled,
          position: onTop ? PopupMenuPosition.under : null,
          offset: onTop ? Offset.zero : const Offset(164, 0),
          color: onTop ? theme.appColors.panelSurface : popupBgColor,
          elevation: 3,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: popupBorderColor, width: 1),
          ),
          constraints: const BoxConstraints(minWidth: 160, maxWidth: 200),
          itemBuilder: (context) => [
            for (final tool in tools)
              PopupMenuItem<int>(
                value: tool.tabIndex,
                enabled: isToolEnabled(tool.tabIndex),
                height: 40,
                child: Row(
                  children: [
                    Icon(
                      tool.icon,
                      size: _menuIconSize,
                      color: tool.tabIndex == selectedTool
                          ? theme.colorScheme.primary
                          : (isToolEnabled(tool.tabIndex) ? defaultColor : disabledColor),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        tool.label,
                        style: TextStyle(
                          fontSize: 13,
                          color: tool.tabIndex == selectedTool
                              ? theme.colorScheme.primary
                              : (isToolEnabled(tool.tabIndex) ? defaultColor : disabledColor),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          child: Material(
            color: selected
                ? activeBgColor
                : Colors.transparent,
            borderRadius: onTop
                ? AppThemeSizes.radiusMedium
                : AppThemeSizes.radiusNavigation,
            child: Container(
              width: topWidth,
              height: onTop
                  ? DashboardSidebarToggleButton.extent
                  : AppThemeSizes.navigationItemHeight,
              padding: onTop
                  ? EdgeInsets.zero
                  : const EdgeInsets.symmetric(horizontal: 12),
              child: onTop
                  ? Center(child: moreIcon)
                  : Row(
                      children: [
                        moreIcon,
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            context.l10n.t('moreTools'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 14, color: color),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      );
    }
  }
}

/// 模拟器入口按平台显示运行数量，复用侧栏通用圆点样式。
class _EmulatorRailButton extends ConsumerWidget {
  const _EmulatorRailButton({
    required this.icon,
    required this.selected,
    required this.tooltip,
    required this.isNarrow,
    this.topWidth,
    required this.onPressed,
  });

  final IconData icon;
  final bool selected;
  final String tooltip;
  final bool isNarrow;
  final double? topWidth;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final counts = ref.watch(runningEmulatorCountsProvider);
    final l10n = context.l10n;
    final platforms = [
      ('navigationEmulatorAndroid', counts.android),
      ('navigationEmulatorHarmony', counts.harmony),
      ('navigationEmulatorIos', counts.ios),
    ];
    final lines = [
      for (final (platform, count) in platforms)
        if (count > 0)
          l10n
              .t(
                count == 1
                    ? 'navigationEmulatorRunningOne'
                    : 'navigationEmulatorRunningMany',
              )
              .replaceAll('{count}', '$count')
              .replaceAll('{platform}', l10n.t(platform)),
    ];
    return _RailButton(
      icon: icon,
      tooltip: tooltip,
      isNarrow: isNarrow,
      topWidth: topWidth,
      selected: selected,
      statusColor: lines.isEmpty ? null : Theme.of(context).colorScheme.primary,
      statusTooltip: lines.join('\n'),
      onPressed: onPressed,
    );
  }
}

class _RailButton extends StatelessWidget {
  const _RailButton({
    required this.icon,
    required this.tooltip,
    required this.isNarrow,
    this.topWidth,
    this.selected = false,
    this.count = 0,
    this.statusColor,
    this.statusTooltip,
    this.isFooter = false,
    this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final bool isNarrow;
  final double? topWidth;
  final bool selected;
  final int count;
  final Color? statusColor;
  final String? statusTooltip;
  final bool isFooter;
  final VoidCallback? onPressed;

  static const double _footerPadding = 4;
  static const double footerSlotHeight =
      AppThemeSizes.navigationItemHeight + 2 * _footerPadding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final Color color;
    if (onPressed == null) {
      color = theme.navigationDisabledForeground;
    } else if (selected) {
      color = theme.colorScheme.primary;
    } else {
      color = theme.navigationForeground;
    }

    if (topWidth != null) {
      return _TopNavigationButton(item: this, color: color, width: topWidth!);
    }

    final activeBgColor = theme.navigationSelectedBackground;
    final verticalPadding = isFooter ? _footerPadding : (isNarrow ? 3.0 : 2.0);

    if (isNarrow) {
      return Tooltip(
        message: tooltip,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: verticalPadding),
          child: Center(
            child: IconButton(
              icon: Stack(
                clipBehavior: Clip.none,
                children: [
                  // 对称留空保持图标与圆点的位置，并让整个圆点可悬浮。
                  Padding(
                    padding: statusColor == null && count == 0
                        ? EdgeInsets.zero
                        : EdgeInsets.all(count > 0 ? 6 : 4),
                    child: Icon(icon, color: color),
                  ),
                  if (statusColor != null)
                    Positioned(
                      top: 0,
                      right: 0,
                      child: _RailStatusDot(
                        color: statusColor!,
                        message: statusTooltip,
                      ),
                    ),
                  if (count > 0)
                    Positioned(
                      top: 0,
                      right: 0,
                      child: _RailCountBadge(count: count, compact: true),
                    ),
                ],
              ),
              iconSize: AppThemeSizes.navigationIconSize,
              onPressed: onPressed,
              style: IconButton.styleFrom(
                fixedSize: Size.square(
                  isFooter ? AppThemeSizes.navigationItemHeight : 48,
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                foregroundColor: color,
                backgroundColor: selected
                    ? activeBgColor
                    : Colors.transparent,
                disabledForegroundColor: theme.navigationDisabledForeground,
                shape: RoundedRectangleBorder(
                  borderRadius: AppThemeSizes.radiusNavigation,
                ),
              ),
            ),
          ),
        ),
      );
    } else {
      return Tooltip(
        message: tooltip,
        child: Padding(
          padding: EdgeInsets.symmetric(
            vertical: verticalPadding,
            horizontal: 12,
          ),
          child: AppNavigationItem(
            icon: icon,
            label: tooltip,
            selected: selected,
            foregroundColor: color,
            onTap: onPressed,
            trailing: count > 0
                ? Padding(
                    padding: const EdgeInsets.only(left: 8, right: 10),
                    child: _RailCountBadge(count: count),
                  )
                : statusColor == null
                ? null
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(width: 8),
                      _RailStatusDot(
                        color: statusColor!,
                        message: statusTooltip,
                      ),
                      const SizedBox(width: 10),
                    ],
                  ),
          ),
        ),
      );
    }
  }
}

/// 导航中的在线数量徽标，悬停时显示本地化的在线数量说明。
class _RailCountBadge extends StatelessWidget {
  const _RailCountBadge({required this.count, this.compact = false});

  final int count;
  final bool compact;

  static const _textStyle = TextStyle(
    fontSize: 10,
    fontWeight: FontWeight.w600,
  );

  static double widthOf(BuildContext context, int count) {
    final painter = TextPainter(
      text: TextSpan(text: '$count', style: _textStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = max(16.0, painter.width.ceilToDouble() + 10);
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final badge = Container(
      constraints: const BoxConstraints(minWidth: 16),
      height: 16,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.primary,
        borderRadius: AppThemeSizes.radiusMedium,
      ),
      child: Text(
        '$count',
        style: _textStyle.copyWith(color: scheme.onPrimary),
      ),
    );
    return Tooltip(
      message: context.l10n
          .t('deviceListOnlineCount')
          .replaceAll('{count}', '$count'),
      child: compact
          ? SizedBox(
              width: 22,
              height: 16,
              child: FittedBox(fit: BoxFit.scaleDown, child: badge),
            )
          : badge,
    );
  }
}

/// 宽窄侧栏共用的服务运行标记；不参与页面选中态。
class _RailStatusDot extends StatelessWidget {
  const _RailStatusDot({required this.color, this.message});

  final Color color;
  final String? message;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: message ?? context.l10n.t('navigationServiceRunning'),
      child: Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
  }
}
