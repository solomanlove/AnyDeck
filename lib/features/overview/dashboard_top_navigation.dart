part of '../dashboard_screen.dart';

/// 折叠后复用侧栏入口，窗口按钮、设备返回和固定工具不参与标签排序。
class _DashboardTopNavigation extends StatelessWidget {
  const _DashboardTopNavigation({
    required this.tools,
    required this.layout,
    required this.selectedTool,
    required this.isToolEnabled,
    required this.onSelected,
    required this.buildTools,
  });

  final List<_RailToolItem> tools;
  final DeviceTabLayout? layout;
  final int selectedTool;
  final bool Function(int) isToolEnabled;
  final ValueChanged<int> onSelected;
  final List<Widget> Function(List<_RailToolItem>, Map<int, double>) buildTools;

  @override
  Widget build(BuildContext context) {
    // 窄窗仅避让原生窗口按钮，释放侧栏开关占用的空间。
    final chrome = DesktopChromePolicy.current;
    final narrow = PrimaryRail.usesNarrowRail(context);
    final leading = narrow
        ? (chrome.usesMacChrome
              ? chrome.toolbarLeadingInset + 8
              : chrome.sidebarToggleLeadingInset)
        : chrome.sidebarToggleLeadingInset +
              DashboardSidebarToggleButton.extent +
              8;
    return Material(
      key: const Key('dashboardTopNavigation'),
      color: Theme.of(context).navigationSurface,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 留白由背景处理拖窗，设备标签自行区分拖窗、切页和右键。
          const DragToMoveArea(child: SizedBox.expand()),
          Padding(
            padding: EdgeInsets.only(left: leading, right: 4),
            child: LayoutBuilder(builder: _buildRow),
          ),
        ],
      ),
    );
  }

  Widget _buildRow(BuildContext context, BoxConstraints constraints) {
    final platform = layout?.platform;
    // 顶部模式仅保留返回设备列表入口，标签管理入口继续放在左侧栏。
    final fixed = _DashboardRailFooter.itemCount + (platform == null ? 0 : 1);
    // 优先展示所有标签，依次收起文字、压缩图标间距，最后为「更多功能」留一格。
    final gap = constraints.maxWidth >= 300 ? 12.0 : 0.0;
    final available = constraints.maxWidth - (platform == null ? gap : 2 * gap);
    final iconWidth = (available / (fixed + tools.length))
        .clamp(28.0, _TopNavigationButton.iconSlot)
        .floorToDouble();
    final room = available - fixed * iconWidth;
    final slots = (room ~/ iconWidth).clamp(1, tools.length);
    final count = slots == tools.length ? slots : slots - 1;
    final visible = tools.take(count).toList();
    final overflow = tools.skip(count).toList();
    final widths = overflow.isEmpty ? _labelWidths(context, room) : null;
    final divider = VerticalDivider(
      width: gap,
      indent: 10,
      endIndent: 10,
      color: Theme.of(context).colorScheme.outlineVariant,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (platform != null) ...[
          _RailButton(
            icon: Icons.arrow_back,
            tooltip: context.l10n.t('backToDevices'),
            isNarrow: true,
            topWidth: iconWidth,
            onPressed: () => onSelected(-1),
          ),
          if (gap > 0) divider,
        ],
        if (visible.isNotEmpty)
          ...buildTools(
            visible,
            widths ?? {for (final item in visible) item.tabIndex: iconWidth},
          ),
        if (overflow.isNotEmpty)
          _RailMoreButton(
            tools: overflow,
            hasSelectedDevice: platform != null,
            selectedTool: selectedTool,
            isToolEnabled: isToolEnabled,
            onSelected: onSelected,
            isNarrow: false,
            topWidth: iconWidth,
          ),
        const Spacer(),
        if (gap > 0) divider,
        _DashboardRailFooter(isNarrow: true, topWidth: iconWidth),
      ],
    );
  }

  /// 按当前语言、字号测量整组标签。预留选中字重，切换时各按钮原位不动。
  Map<int, double>? _labelWidths(BuildContext context, double room) {
    final scaler = MediaQuery.textScalerOf(context);
    if (room < tools.length * 54 || scaler.scale(12) > 20) return null;
    final painter = TextPainter(
      text: TextSpan(
        text: tools.map((tool) => tool.label).join('\n'),
        style: _TopNavigationButton.labelStyle(context),
      ),
      textScaler: scaler,
      textDirection: Directionality.of(context),
    )..layout();
    final lines = painter.computeLineMetrics();
    painter.dispose();
    if (lines.length != tools.length) return null;

    final widths = <int, double>{};
    for (var i = 0; i < tools.length; i++) {
      final count = tools[i].count;
      final width = lines[i].width.ceilToDouble() +
          _TopNavigationButton.labelInset +
          (count > 0 ? 6 + _RailCountBadge.widthOf(context, count) : 0);
      widths[tools[i].tabIndex] = width;
      room -= width;
    }
    if (room < 0) return null;
    final extra = min(18.0, (room / tools.length).floorToDouble());
    return widths.map((id, width) => MapEntry(id, width + extra));
  }
}

/// 顶栏按钮沿用侧栏的选中、禁用、运行圆点和提示，仅调整横排尺寸。
class _TopNavigationButton extends StatelessWidget {
  const _TopNavigationButton({
    required this.item,
    required this.color,
    required this.width,
  });

  static const iconSlot = 36.0;
  static const iconSize = 18.0;
  static const _spacing = 5.0;
  static const _labelPadding = 6.0;
  static const _margin = 1.0;
  static const labelInset = iconSize + _spacing + 2 * (_labelPadding + _margin);

  static TextStyle labelStyle(BuildContext context) =>
      DefaultTextStyle.of(context).style.copyWith(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        height: 1.2,
        letterSpacing: 0,
      );

  final _RailButton item;
  final Color color;
  final double width;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final withLabel = width > iconSlot;
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: _margin, vertical: 4),
        child: Tooltip(
          message: item.tooltip,
          child: Semantics(
            selected: item.selected,
            button: true,
            enabled: item.onPressed != null,
            child: Material(
              color: item.selected
                  ? theme.navigationSelectedBackground
                  : Colors.transparent,
              borderRadius: AppThemeSizes.radiusMedium,
              child: InkWell(
                onTap: item.onPressed,
                borderRadius: AppThemeSizes.radiusMedium,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: withLabel ? _labelPadding : 0,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(item.icon, color: color, size: iconSize),
                          if (withLabel) ...[
                            const SizedBox(width: _spacing),
                            Flexible(
                              child: Text(
                                item.tooltip,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: labelStyle(context).copyWith(
                                  color: color,
                                  fontWeight: item.selected
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                            if (item.count > 0) ...[
                              const SizedBox(width: 6),
                              _RailCountBadge(count: item.count),
                            ],
                          ],
                        ],
                      ),
                    ),
                    if (item.statusColor != null)
                      Positioned(
                        top: 1,
                        right: 1,
                        child: _RailStatusDot(
                          color: item.statusColor!,
                          message: item.statusTooltip,
                        ),
                      ),
                    if (item.count > 0 && !withLabel)
                      Positioned(
                        top: 0,
                        right: 0,
                        child: _RailCountBadge(count: item.count, compact: true),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
