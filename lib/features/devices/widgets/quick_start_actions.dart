import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/app_theme.dart';
import '../model/device_context_action.dart';

/// 首次连接成功后的操作栏。宿主传入 [name]、按设备能力过滤的 [actions]，
/// 通过 [onAction] 打开对应工具，或通过 [onClose] 确认并收起。
class QuickStartActions extends StatelessWidget {
  const QuickStartActions({
    super.key,
    required this.name,
    required this.actions,
    required this.onAction,
    required this.onClose,
  });

  final String name;
  final List<DeviceContextAction> actions;
  final ValueChanged<DeviceContextAction> onAction;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final t = context.l10n.t;
    return SingleChildScrollView(
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: colors.primaryContainer,
          borderRadius: AppThemeSizes.radiusLarge,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.check_circle_outline,
                  color: colors.onPrimaryContainer,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    t('quickStartConnected').replaceAll('{name}', name),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.onPrimaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: onClose,
                  style: TextButton.styleFrom(
                    foregroundColor: colors.onPrimaryContainer,
                  ),
                  child: Text(t('startDone')),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final action in actions)
                  FilledButton.tonal(
                    key: ValueKey('start-action-${action.name}'),
                    onPressed: () => onAction(action),
                    child: Text(t('startAction_${action.name}')),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
