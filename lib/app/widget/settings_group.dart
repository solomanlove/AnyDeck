import 'package:material_ui/material_ui.dart';

import '../theme/settings_group_theme.dart';

/// 设置页的标准分组卡片，外部显示 [title]，卡片内自动为 [children] 添加行间分隔线。
/// [titleHelp] 有值时在标题旁显示信息图标，鼠标悬停可查看说明。
/// [titleActions] 放在标题右侧，宽度不足时整组换行靠右。
/// 将每一项设置作为一个子控件传入，行内容可用 [SettingsControlRow]。
class SettingsSectionCard extends StatelessWidget {
  const SettingsSectionCard({
    super.key,
    required this.title,
    this.titleHelp,
    this.titleActions,
    required this.children,
  });
  final String title;
  final String? titleHelp;
  final Widget? titleActions;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final label = Text(title, style: theme.settingsGroupTitle);
    final heading = titleHelp == null
        ? label
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: label),
              const SizedBox(width: 4),
              Tooltip(
                message: titleHelp!,
                waitDuration: const Duration(milliseconds: 300),
                constraints: const BoxConstraints(maxWidth: 320),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(
                    Icons.info_outline,
                    size: 16,
                    color: theme.settingsGroupTitle.color,
                  ),
                ),
              ),
            ],
          );

    // 过滤掉不可见的空控件，避免渲染多余的分割线
    final visibleChildren = children.where((child) {
      if (child is SizedBox &&
          (child.width == null || child.width == 0) &&
          (child.height == null || child.height == 0) &&
          child.child == null) {
        return false;
      }
      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: titleActions == null
              ? heading
              : OverflowBar(
                  alignment: MainAxisAlignment.spaceBetween,
                  overflowAlignment: OverflowBarAlignment.end,
                  spacing: 8,
                  children: [heading, titleActions!],
                ),
        ),
        Container(
          decoration: theme.settingsCardDecoration,
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < visibleChildren.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: theme.settingsRowDivider,
                    ),
                  visibleChildren[i],
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 设置项的双栏布局。[label] 和可选的 [subtitle] 描述右侧的 [child]。
/// 内容区过窄时自动上下排列，适用于按钮组、开关和选择器。
class SettingsControlRow extends StatelessWidget {
  const SettingsControlRow({
    super.key,
    required this.label,
    this.subtitle,
    this.child,
  });
  final String label;
  final String? subtitle;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final textColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: theme.settingsRowTitle),
        if (subtitle case final value? when value.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(value, style: theme.settingsRowSubtitle),
        ],
      ],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final control = child;
          if (control == null) return textColumn;
          // 窄内容区改为上下排列，接收端名称和操作按钮不挤压说明。
          if (constraints.maxWidth < 480) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [textColumn, const SizedBox(height: 12), control],
            );
          }
          return Row(
            children: [
              Expanded(child: textColumn),
              const SizedBox(width: 16),
              control,
            ],
          );
        },
      ),
    );
  }
}
