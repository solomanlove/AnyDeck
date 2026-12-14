import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/widget/app_toast.dart';
import '../../../app/widget/device_os_logo_widget.dart';
import '../../overview/model/platform_distribution_type.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/emulator/ios/ios_simulator.dart';
import '../../../core/emulator/ios/ios_simulator_providers.dart';
import 'emulator_empty_state.dart';
import 'emulator_list_table_header.dart';
import 'emulator_platform_tabs.dart';

/// iOS Xcode 模拟器独立管理视图。
///
/// 提供搜索、启动、显示窗口、停止和抹掉数据操作。
class IosSimulatorsView extends ConsumerStatefulWidget {
  const IosSimulatorsView({super.key});

  @override
  ConsumerState<IosSimulatorsView> createState() => _IosSimulatorsViewState();
}

class _IosSimulatorsViewState extends ConsumerState<IosSimulatorsView> {
  final TextEditingController _searchController = TextEditingController();
  String _filter = '';
  String? _selectedUdid;
  bool _isActionBusy = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final simulatorsAsync = ref.watch(iosSimulatorsProvider);

    final allItems = simulatorsAsync.value ?? [];
    if (allItems.isEmpty) {
      return EmulatorEmptyState(
        platform: EmulatorPlatform.ios,
        isScanning: simulatorsAsync.isLoading,
      );
    }

    final filtered = allItems.where((sim) {
      if (_filter.isEmpty) return true;
      final q = _filter.toLowerCase();
      return sim.name.toLowerCase().contains(q) ||
          sim.runtime.toLowerCase().contains(q) ||
          sim.udid.toLowerCase().contains(q);
    }).toList();

    final selectedSim = allItems.cast<IosSimulator?>().firstWhere(
          (s) => s?.udid == _selectedUdid,
          orElse: () => null,
        );

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 650;

        final searchField = SizedBox(
          width: compact ? 180 : 220,
          child: TextField(
            controller: _searchController,
            style: theme.textTheme.bodyMedium,
            onChanged: (val) => setState(() => _filter = val.trim()),
            decoration: InputDecoration(
              isDense: true,
              contentPadding: AppThemeSizes.searchFieldContentPadding,
              prefixIconConstraints: AppThemeSizes.searchFieldIconConstraints,
              suffixIconConstraints: AppThemeSizes.searchFieldIconConstraints,
              prefixIcon: const Icon(CupertinoIcons.search, size: 18),
              suffixIcon: _filter.isNotEmpty
                  ? IconButton(
                      icon: const Icon(CupertinoIcons.clear_circled, size: 16),
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _filter = '');
                      },
                    )
                  : null,
              hintText: l10n.t('iosSimulatorSearch'),
              border: const OutlineInputBorder(
                borderRadius: AppThemeSizes.radiusNavigation,
              ),
            ),
          ),
        );

        Widget content;
        if (filtered.isEmpty) {
          content = Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                buildPlatformIcon(PlatformDistributionType.ios, size: 48),
                const SizedBox(height: 12),
                Text(
                  l10n.t('iosSimulatorNoMatches'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  l10n
                      .t('emulatorSearchNoMatches')
                      .replaceAll('{query}', _filter),
                  style: const TextStyle(fontSize: 13, color: Colors.grey),
                ),
              ],
            ),
          );
        } else {
          content = _buildTable(context, filtered, isDark);
        }

        final toolbar = _buildToolbar(context, selectedSim);
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 12, 28, 12),
              child: Row(
                children: [
                  searchField,
                  if (!compact)
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: toolbar,
                      ),
                    ),
                ],
              ),
            ),
            if (compact)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(28, 0, 28, 12),
                child: toolbar,
              ),
            const Divider(height: 1),
            Expanded(child: content),
          ],
        );
      },
    );
  }

  Widget _buildToolbar(BuildContext context, IosSimulator? selected) {
    final hasSelection = selected != null;
    final isBooted = selected?.isBooted ?? false;
    final l10n = context.l10n;

    return Wrap(
      spacing: 8,
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilledButton.icon(
          icon: Icon(
            isBooted ? Icons.open_in_new : CupertinoIcons.play_arrow,
            size: 16,
          ),
          label: Text(
            l10n.t(isBooted ? 'iosSimulatorShowWindow' : 'iosSimulatorStart'),
          ),
          onPressed: hasSelection && !_isActionBusy
              ? () => _openSimulator(selected)
              : null,
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.primary,
            foregroundColor: Theme.of(context).colorScheme.onPrimary,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          ),
        ),
        OutlinedButton.icon(
          icon: const Icon(CupertinoIcons.stop, size: 16),
          label: Text(l10n.t('stop')),
          onPressed: hasSelection && isBooted && !_isActionBusy
              ? () => _shutdownSimulator(selected)
              : null,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          ),
        ),
        OutlinedButton.icon(
          icon: const Icon(CupertinoIcons.delete, size: 16),
          label: Text(l10n.t('iosSimulatorEraseData')),
          onPressed: hasSelection && !isBooted && !_isActionBusy
              ? () => _eraseSimulator(selected)
              : null,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          ),
        ),
        IconButton(
          tooltip: l10n.t('iosSimulatorOpenApp'),
          icon: const Icon(Icons.open_in_new, size: 20),
          onPressed: _isActionBusy ? null : () => _openSimulator(null),
        ),
        IconButton(
          tooltip: l10n.t('emulatorListRefresh'),
          icon: const Icon(CupertinoIcons.refresh, size: 20),
          onPressed: () => ref.invalidate(iosSimulatorsProvider),
        ),
      ],
    );
  }

  Widget _buildTable(BuildContext context, List<IosSimulator> list, bool isDark) {
    final l10n = context.l10n;
    return ListView.builder(
      itemCount: list.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return const EmulatorListTableHeader(
            columns: [
              (labelKey: 'iosSimulatorNameCol', flex: 3),
              (labelKey: 'iosSimulatorRuntimeCol', flex: 2),
              (labelKey: 'emulatorStatusCol', flex: 1),
              (labelKey: 'storageUsed', flex: 1),
              (labelKey: 'iosSimulatorUdidCol', flex: 3),
            ],
            actionsWidth: 80,
          );
        }
        final item = list[index - 1];
        final isSelected = item.udid == _selectedUdid;

        return InkWell(
          onTap: () => setState(() => _selectedUdid = item.udid),
          onDoubleTap: _isActionBusy ? null : () => _openSimulator(item),
          child: Container(
            height: 56,
            decoration: BoxDecoration(
              color: isSelected
                  ? Theme.of(
                      context,
                    ).colorScheme.primaryContainer.withValues(alpha: 0.35)
                  : index % 2 == 0
                  ? null
                  : Theme.of(
                      context,
                    ).colorScheme.surfaceContainerLowest.withValues(alpha: 0.5),
              border: Border(
                bottom: BorderSide(
                  color: Theme.of(context).dividerColor.withValues(alpha: 0.2),
                  width: 0.5,
                ),
              ),
            ),
            padding: AppThemeSizes.emulatorTablePadding,
            child: Row(
              children: [
                // 状态指示
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: item.isBooted
                        ? Theme.of(context).colorScheme.primary
                        : Colors.grey.shade400,
                  ),
                ),
                const SizedBox(width: 12),
                // 模拟器名称
                Expanded(
                  flex: 3,
                  child: Text(
                    item.name,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                // 运行时系统
                Expanded(
                  flex: 2,
                  child: Text(
                    item.runtime,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).appColors.toolbarForeground,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                // 状态文本
                Expanded(
                  flex: 1,
                  child: Text(
                    l10n.t(
                      item.isBooted ? 'emulatorListRunning' : 'emulatorListStopped',
                    ),
                    style: TextStyle(
                      fontSize: 12,
                      color: item.isBooted
                          ? Theme.of(context).colorScheme.primary
                          : Colors.grey,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                // 存储占用
                Expanded(
                  flex: 1,
                  child: Text(
                    item.displayDataSize,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ),
                // UDID（点击可复制）
                Expanded(
                  flex: 3,
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          item.udid,
                          style: const TextStyle(
                            fontSize: 11,
                            fontFamily: 'monospace',
                            color: Colors.grey,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(CupertinoIcons.doc_on_doc, size: 14),
                        tooltip: l10n.t('iosSimulatorCopyUdid'),
                        splashRadius: 16,
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: item.udid));
                          AppToast.show(
                            context,
                            l10n.t('iosSimulatorUdidCopied'),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                // 操作
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!item.isBooted)
                      IconButton(
                        icon: Icon(CupertinoIcons.play_circle,
                            color: Theme.of(context).colorScheme.primary, size: 20),
                        tooltip: l10n.t('iosSimulatorStart'),
                        onPressed: _isActionBusy
                            ? null
                            : () => _openSimulator(item),
                      )
                    else
                      IconButton(
                        icon: const Icon(CupertinoIcons.stop_circle,
                            color: Colors.orange, size: 20),
                        tooltip: l10n.t('stop'),
                        onPressed: _isActionBusy
                            ? null
                            : () => _shutdownSimulator(item),
                      ),
                    if (item.dataPath != null)
                      IconButton(
                        icon: const Icon(CupertinoIcons.folder, size: 20),
                        tooltip: l10n.t('iosSimulatorOpenDataFolder'),
                        onPressed: () => ref
                            .read(iosSimulatorServiceProvider)
                            .openDataFolder(item.dataPath!),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 启动关机设备或唤出运行中设备的窗口，阻止重复操作。
  Future<void> _openSimulator(IosSimulator? sim) async {
    if (_isActionBusy) return;
    setState(() => _isActionBusy = true);
    final service = ref.read(iosSimulatorServiceProvider);
    final needsBoot = sim != null && !sim.isBooted;
    if (needsBoot) {
      AppToast.show(
        context,
        context.l10n.t('emulatorStarting'),
        type: AppToastType.info,
      );
    }
    final ok = switch (sim) {
      null => await service.openSimulatorApp(),
      _ when needsBoot => await service.bootSimulator(sim.udid),
      _ => await service.showSimulatorWindow(sim.udid),
    };
    if (!mounted) return;
    setState(() => _isActionBusy = false);
    // 启动成功但窗口打开失败时，列表仍需反映设备的最新状态。
    if (sim != null) ref.invalidate(iosSimulatorsProvider);
    if (!ok) {
      final key = needsBoot
          ? 'iosSimulatorStartFailed'
          : 'iosSimulatorOpenFailed';
      AppToast.show(context, context.l10n.t(key), isError: true);
    } else if (needsBoot) {
      AppToast.show(context, context.l10n.t('iosSimulatorStarted'));
    }
  }

  Future<void> _shutdownSimulator(IosSimulator sim) async {
    setState(() => _isActionBusy = true);
    final ok = await ref.read(iosSimulatorServiceProvider).shutdownSimulator(sim.udid);
    _finishAction(
      sim,
      ok ? 'iosSimulatorStopped' : 'iosSimulatorStopFailed',
      success: ok,
    );
  }

  Future<void> _eraseSimulator(IosSimulator sim) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.l10n.t('iosSimulatorEraseTitle')),
        content: Text(
          ctx.l10n.t('iosSimulatorEraseConfirm').replaceAll('{name}', sim.name),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.l10n.t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            child: Text(ctx.l10n.t('iosSimulatorErase')),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    setState(() => _isActionBusy = true);
    final ok = await ref.read(iosSimulatorServiceProvider).eraseSimulator(sim.udid);
    _finishAction(
      sim,
      ok ? 'iosSimulatorErased' : 'iosSimulatorEraseFailed',
      success: ok,
    );
  }

  /// 按操作结束时的界面语言提示结果，成功时重新读取列表。
  void _finishAction(IosSimulator sim, String key, {required bool success}) {
    if (!mounted) return;
    setState(() => _isActionBusy = false);
    final message = context.l10n.t(key).replaceAll('{name}', sim.name);
    AppToast.show(context, message, isError: !success);
    if (success) ref.invalidate(iosSimulatorsProvider);
  }
}
