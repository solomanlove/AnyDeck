part of '../dashboard_screen.dart';

/// 设置页通用组件扩展，包含分组卡片、设置行、下拉胶囊选择器与动作链接。
extension _SettingsTabWidgets on _SettingsTab {
  Widget _buildSectionCard(
    BuildContext context, {
    required String title,
    required List<Widget> children,
  }) => SettingsSectionCard(title: title, children: children);

  Widget _buildSettingRow(
    BuildContext context, {
    required String label,
    String? subtitle,
    required Widget child,
  }) => SettingsControlRow(label: label, subtitle: subtitle, child: child);

  /// 构建现代 macOS / iOS 胶囊型下拉选择器。
  ///
  /// [value]: 当前选中的值。
  /// [items]: 下拉选项列表。
  /// [onChanged]: 选项变更回调，为 null 时表示禁用。
  /// [alignMenu]: 让设置菜单与选择器等宽、边缘对齐并从下方展开。
  /// [compact]: 常规设置缩小最小宽度并将箭头固定在右侧。
  Widget _buildDropdownSelector<T>(
    BuildContext context, {
    required T value,
    required List<_DropdownOption<T>> items,
    required ValueChanged<T>? onChanged,
    bool alignMenu = false,
    bool compact = false,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final currentItem = items.firstWhere(
      (item) => item.value == value,
      orElse: () => items.first,
    );
    // 对齐菜单按实际语言和文字缩放计算宽度，避免英文选项挤出箭头。
    final menuWidth = alignMenu
        ? items.fold<double>(compact ? 100 : 112, (width, item) {
            final painter = TextPainter(
              text: TextSpan(
                text: item.label,
                style: DefaultTextStyle.of(context).style.copyWith(fontSize: 13),
              ),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
            )..layout();
            final colorWidth = item.color == null ? 0 : 22;
            final measured = min(painter.width + 44 + colorWidth, 240.0);
            painter.dispose();
            return max(width, measured);
          })
        : null;

    const selectorRadius = AppThemeSizes.radiusMedium;
    return PopupMenuButton<T>(
      initialValue: alignMenu ? null : value,
      tooltip: '',
      // shape 只影响弹出菜单；触发按钮的水波纹必须单独匹配外框圆角。
      borderRadius: selectorRadius,
      // 选项铺到外框，由菜单裁切首尾圆角，相邻选项的交界保持直角。
      menuPadding: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      enabled: onChanged != null,
      position: alignMenu ? PopupMenuPosition.under : null,
      offset: alignMenu ? const Offset(0, 4) : const Offset(0, 34),
      constraints: alignMenu
          ? BoxConstraints.tightFor(width: menuWidth)
          : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: isDark ? Colors.white12 : const Color(0xFFE2E8F0),
        ),
      ),
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      elevation: 4,
      onSelected: onChanged,
      itemBuilder: (context) => items
          .map(
            (item) => PopupMenuItem<T>(
              value: item.value,
              height: 34,
              child: Row(
                children: [
                  if (item.color != null) ...[
                    Icon(Icons.circle, size: 14, color: item.color),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      item.label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: item.value == value
                            ? FontWeight.w600
                            : FontWeight.normal,
                        color: item.value == value
                            ? theme.colorScheme.primary
                            : (isDark ? Colors.white : const Color(0xFF1E293B)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
          .toList(),
      child: Opacity(
        opacity: onChanged == null ? 0.45 : 1.0,
        // 背景绘制到 Material 墨水层，避免实色 Container 遮住点击反馈。
        child: Ink(
          width: menuWidth,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: isDark
                ? Colors.white.withValues(alpha: 0.04)
                : Colors.white,
            borderRadius: selectorRadius,
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.12)
                  : const Color(0xFFE2E8F0),
              width: 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (currentItem.color != null) ...[
                Icon(Icons.circle, size: 14, color: currentItem.color),
                const SizedBox(width: 8),
              ],
              Flexible(
                fit: compact ? FlexFit.tight : FlexFit.loose,
                child: Text(
                  currentItem.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: isDark ? Colors.white : const Color(0xFF1E293B),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                CupertinoIcons.chevron_down,
                size: 12,
                color: isDark ? Colors.white60 : const Color(0xFF64748B),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 构建现代文本链接按钮，支持悬停指针与自定义颜色。
  ///
  /// [text]: 按钮文案。
  /// [onTap]: 点击回调，为 null 时禁用。
  /// [context]: 用于读取当前主题主色。
  /// [color]: 可选文本颜色，默认主题主色，危险操作传红色。
  Widget _buildTextActionButton({
    required BuildContext context,
    required String text,
    required VoidCallback? onTap,
    Color? color,
  }) {
    final foreground = color ?? Theme.of(context).colorScheme.primary;
    return MouseRegion(
      cursor: onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: onTap != null
                  ? foreground
                  : foreground.withValues(alpha: 0.4),
            ),
          ),
        ),
      ),
    );
  }
}

/// 下拉菜单选项数据模型；[color] 可在主题色选项前显示颜色预览。
class _DropdownOption<T> {
  const _DropdownOption({required this.value, required this.label, this.color});

  final T value;
  final String label;
  final Color? color;
}
