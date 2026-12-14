import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/app_theme.dart';

/// DevEco 和 iOS 模拟器列表共用的本地化表头。
///
/// [columns] 按数据行顺序提供文案键和列宽权重，[actionsWidth] 与末尾操作区等宽。
/// 将此组件放在列表首行，切换语言时各列标题会随当前 Locale 更新。
class EmulatorListTableHeader extends StatelessWidget {
  const EmulatorListTableHeader({
    super.key,
    required this.columns,
    required this.actionsWidth,
  });

  final List<({String labelKey, int flex})> columns;
  final double actionsWidth;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final style = theme.textTheme.titleSmall?.copyWith(
      fontSize: 12,
      fontWeight: FontWeight.bold,
      color: theme.colorScheme.onSurfaceVariant,
    );

    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
        border: Border(
          bottom: BorderSide(
            color: theme.dividerColor.withValues(alpha: 0.5),
            width: 1,
          ),
        ),
      ),
      padding: AppThemeSizes.emulatorTablePadding,
      child: Row(
        children: [
          const SizedBox(width: 20),
          for (final column in columns)
            Expanded(
              flex: column.flex,
              child: Text(l10n.t(column.labelKey), style: style),
            ),
          SizedBox(
            width: actionsWidth,
            child: Text(l10n.t('emulatorActionsCol'), style: style),
          ),
        ],
      ),
    );
  }
}
