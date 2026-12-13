part of '../dashboard_screen.dart';

/// 侧栏底部与顶栏右侧共用的固定工具，控制台仅切换面板，保留设备选择。
class _DashboardRailFooter extends ConsumerWidget {
  const _DashboardRailFooter({required this.isNarrow, this.topWidth});

  static const itemCount = 4;

  final bool isNarrow;
  final double? topWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final newVersion = ref.watch(availableUpdateVersionProvider);
    final selectedTool = ref.watch(selectedToolTabProvider);
    final consoleOpen = ref.watch(
      consoleDockProvider.select((state) => state.isOpen),
    );
    final mcpRunning = ref.watch(
      mcpServerProvider.select((state) => state.isRunning),
    );
    return Flex(
      direction: topWidth == null ? Axis.vertical : Axis.horizontal,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _RailButton(
          icon: CupertinoIcons.question_circle,
          isFooter: true,
          topWidth: topWidth,
          tooltip: context.l10n.t('wanAndroid'),
          isNarrow: isNarrow,
          selected: selectedTool == 13,
          onPressed: () => context.goNamed(AppRouteNames.wanAndroid),
        ),
        _RailButton(
          icon: CupertinoIcons.sparkles,
          isFooter: true,
          topWidth: topWidth,
          tooltip: context.l10n.t('aiMcp'),
          isNarrow: isNarrow,
          selected: selectedTool == 14,
          statusColor: mcpRunning ? Theme.of(context).colorScheme.primary : null,
          onPressed: () => context.goNamed(AppRouteNames.mcp),
        ),
        _RailButton(
          icon: CupertinoIcons.doc_plaintext,
          isFooter: true,
          topWidth: topWidth,
          tooltip: context.l10n.t('console'),
          isNarrow: isNarrow,
          selected: consoleOpen,
          onPressed: ref.read(consoleDockProvider.notifier).toggle,
        ),
        _RailButton(
          icon: CupertinoIcons.settings,
          isFooter: true,
          topWidth: topWidth,
          tooltip: context.l10n.t('settings'),
          isNarrow: isNarrow,
          selected: selectedTool == 12,
          statusColor: newVersion == null ? null : Theme.of(context).colorScheme.primary,
          statusTooltip: newVersion == null ? null : context.l10n.t('updateAvailable').replaceAll('{version}', newVersion),
          onPressed: () => context.goNamed(AppRouteNames.settings),
        ),
      ],
    );
  }
}
