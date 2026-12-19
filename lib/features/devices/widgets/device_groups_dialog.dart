import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/device_groups/device_groups_controller.dart';
import '../../../core/providers/modules/registered_device_model.dart';
import 'device_group_field.dart';
import 'device_group_name_dialog.dart';
import 'device_group_selector.dart';

/// 管理默认分组与自定义分组，并按物理设备保存自定义成员。
///
/// [devices] 和 [names] 来自设备工作区的完整列表，不受当前搜索与筛选影响；
/// [initialGroupId] 用于打开时定位，默认分组仅展示自动归类结果。
class DeviceGroupsDialog extends ConsumerStatefulWidget {
  const DeviceGroupsDialog({
    super.key,
    required this.devices,
    required this.names,
    this.initialGroupId,
  });

  final List<RegisteredDevice> devices;
  final Map<String, String> names;
  final String? initialGroupId;

  @override
  ConsumerState<DeviceGroupsDialog> createState() => _DeviceGroupsDialogState();
}

class _DeviceGroupsDialogState extends ConsumerState<DeviceGroupsDialog> {
  late final _selection = ValueNotifier<String?>(widget.initialGroupId);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  /// 写入完成后再更新界面；失败时保留原成员并允许重试。
  Future<void> _mutate(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        final message = error is ArgumentError ? error.message : null;
        setState(
          () => _error =
              message is String && message.startsWith('deviceGroupName')
              ? message
              : 'deviceGroupSaveFailed',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editName(DeviceGroupsState groups, [DeviceGroup? group]) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => DeviceGroupNameDialog(groups: groups, group: group),
    );
    if (name == null || !mounted) return;
    await _mutate(() async {
      final controller = ref.read(deviceGroupsProvider.notifier);
      if (group == null) {
        _selection.value = await controller.createGroup(name);
      } else {
        await controller.renameGroup(group.id, name);
      }
    });
  }

  Future<void> _delete(DeviceGroup group) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.t('deviceGroupDelete')),
        content: Text(
          context.l10n
              .t('deviceGroupDeleteConfirm')
              .replaceAll('{name}', group.name),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.l10n.t('cancel')),
          ),
          FilledButton(
            key: const Key('deviceGroupDeleteConfirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.l10n.t('delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _mutate(() async {
      await ref.read(deviceGroupsProvider.notifier).deleteGroup(group.id);
      _selection.value = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(deviceGroupsProvider);
    final groups = data.value;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        insetPadding: const EdgeInsets.all(16),
        titlePadding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
        contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        title: _buildTitle(context, groups),
        content: SizedBox(
          width: 520,
          height: 400,
          child: groups == null
              ? Center(
                  child: data.hasError
                      ? Text(context.l10n.t('deviceGroupLoadFailed'))
                      : const CircularProgressIndicator(),
                )
              : ValueListenableBuilder<String?>(
                  valueListenable: _selection,
                  builder: (context, selected, _) {
                    final group = groups.groups.firstWhere(
                      (group) => group.id == selected,
                      orElse: () => groups.groups.first,
                    );
                    return _buildContent(context, groups, group);
                  },
                ),
        ),
        actions: [
          if (_busy)
            const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: Text(context.l10n.t('close')),
          ),
        ],
      ),
    );
  }

  /// 新建入口与标题同排，窄窗或大字号下用带提示的加号保留标题空间。
  Widget _buildTitle(BuildContext context, DeviceGroupsState? groups) {
    final label = context.l10n.t('deviceGroupCreate');
    final onCreate = groups == null || _busy ? null : () => _editName(groups);
    final compact =
        MediaQuery.sizeOf(context).width < 520 ||
        MediaQuery.textScalerOf(context).scale(14) > 16;
    return Row(
      children: [
        Expanded(
          child: Text(
            context.l10n.t('deviceGroupManage'),
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontSize: 20, fontWeight: FontWeight.w600),
          ),
        ),
        if (compact)
          IconButton(
            key: const Key('deviceGroupCreate'),
            tooltip: label,
            onPressed: onCreate,
            icon: const Icon(Icons.add),
          )
        else
          TextButton.icon(
            key: const Key('deviceGroupCreate'),
            onPressed: onCreate,
            icon: const Icon(Icons.add, size: 18),
            label: Text(label),
          ),
      ],
    );
  }

  Widget _buildContent(
    BuildContext context,
    DeviceGroupsState groups,
    DeviceGroup group,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      // 固定分组操作区，只有下方成员共用滚动视口。
      _buildHeader(context, groups, group),
      Expanded(
        child: CustomScrollView(
          primary: false,
          slivers: [
            if (widget.devices.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Text(context.l10n.t('deviceGroupNoDevices')),
                ),
              )
            else
              SliverList.builder(
                itemCount: widget.devices.length,
                itemBuilder: (context, index) =>
                    _buildMember(groups, group, widget.devices[index]),
              ),
          ],
        ),
      ),
    ],
  );

  Widget _buildHeader(
    BuildContext context,
    DeviceGroupsState groups,
    DeviceGroup group,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      DeviceGroupField(
        label: context.l10n.t('deviceGroupFilter'),
        child: Row(
          children: [
            Expanded(
              child: DeviceGroupSelector(
                groups: groups.groups,
                selectedGroupId: group.id,
                enabled: !_busy,
                inEditor: true,
                onSelected: (value) => _selection.value = value,
              ),
            ),
            if (!group.isBuiltIn) ...[
              const SizedBox(width: 6),
              IconButton(
                key: const Key('deviceGroupRename'),
                tooltip: context.l10n.t('deviceGroupRename'),
                onPressed: _busy ? null : () => _editName(groups, group),
                icon: const Icon(Icons.edit_outlined, size: 19),
              ),
              IconButton(
                key: const Key('deviceGroupDelete'),
                tooltip: context.l10n.t('deviceGroupDelete'),
                onPressed: _busy ? null : () => _delete(group),
                color: Theme.of(context).colorScheme.error,
                icon: const Icon(Icons.delete_outline, size: 20),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 8),
      // 保存失败时在说明位置提示，避免额外占用成员列表的高度。
      Text(
        context.l10n.t(
          _error ??
              (group.isBuiltIn
                  ? 'deviceGroupAutomatic'
                  : 'deviceGroupMembersHint'),
        ),
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: _error == null
              ? Theme.of(context).colorScheme.onSurfaceVariant
              : Theme.of(context).colorScheme.error,
        ),
      ),
      const SizedBox(height: 10),
      const Divider(height: 1),
      const SizedBox(height: 4),
    ],
  );

  Widget _buildMember(
    DeviceGroupsState groups,
    DeviceGroup group,
    RegisteredDevice device,
  ) => CheckboxListTile(
    key: ValueKey('deviceGroupMember-${device.id}'),
    value: groups.matches(group.id, device),
    onChanged: group.isBuiltIn || _busy
        ? null
        : (value) => _mutate(
            () => ref
                .read(deviceGroupsProvider.notifier)
                .setMembership(group.id, device, value!),
          ),
    controlAffinity: ListTileControlAffinity.leading,
    // 缩小双行成员的留白，放大字号时仍按两行文字的实际高度增长。
    minTileHeight: 48,
    minVerticalPadding: 7,
    horizontalTitleGap: 6,
    shape: const RoundedRectangleBorder(
      borderRadius: AppThemeSizes.radiusMedium,
    ),
    contentPadding: EdgeInsets.zero,
    title: Text(
      widget.names[device.id] ?? device.displayName,
      style: TextStyle(
        fontSize: 14,
        height: 18 / 14,
        fontWeight: FontWeight.w500,
        color: Theme.of(context).colorScheme.onSurface,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    subtitle: Text(
      device.serial ?? device.id,
      style: TextStyle(
        fontSize: 12,
        height: 16 / 12,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
  );
}
