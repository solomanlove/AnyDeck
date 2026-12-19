import 'package:material_ui/material_ui.dart';

/// 分组弹框的字段布局，将 [label] 固定在 [child] 上方，避免滚动时裁切浮动标签。
///
/// [child] 可以是分组选择器或名称输入框，字段宽度跟随弹框内容区。
class DeviceGroupField extends StatelessWidget {
  const DeviceGroupField({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        child,
      ],
    );
  }
}
