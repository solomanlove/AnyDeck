import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/device_groups/device_groups_controller.dart';
import 'device_group_field.dart';

/// 新建或重命名设备分组；校验与数据层共用规则，取消时不写入存储。
///
/// [groups] 为当前分组快照；[group] 为空时创建，否则编辑该自定义分组。
class DeviceGroupNameDialog extends StatefulWidget {
  const DeviceGroupNameDialog({super.key, required this.groups, this.group});

  final DeviceGroupsState groups;
  final DeviceGroup? group;

  @override
  State<DeviceGroupNameDialog> createState() => _DeviceGroupNameDialogState();
}

class _DeviceGroupNameDialogState extends State<DeviceGroupNameDialog> {
  late final _controller = TextEditingController(text: widget.group?.name);
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState!.validate()) {
      Navigator.of(context).pop(_controller.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      context.l10n.t(
        widget.group == null ? 'deviceGroupCreate' : 'deviceGroupRename',
      ),
    ),
    content: SizedBox(
      width: 320,
      child: DeviceGroupField(
        label: context.l10n.t('deviceGroupName'),
        child: Form(
          key: _formKey,
          child: TextFormField(
            key: const Key('deviceGroupNameInput'),
            controller: _controller,
            autofocus: true,
            style: Theme.of(context).textTheme.bodyMedium,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _submit(),
            validator: (value) {
              final error = widget.groups.validateName(
                value ?? '',
                excludingId: widget.group?.id,
              );
              return error == null ? null : context.l10n.t(error);
            },
            decoration: _nameDecoration(context),
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(context.l10n.t('cancel')),
      ),
      FilledButton(
        key: const Key('deviceGroupNameSave'),
        onPressed: _submit,
        child: Text(context.l10n.t('save')),
      ),
    ],
  );

  /// 名称输入与分组选择器共用圆角、图标尺寸和常规高度。
  InputDecoration _nameDecoration(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    const border = OutlineInputBorder(borderRadius: AppThemeSizes.radiusMedium);
    return InputDecoration(
      isDense: true,
      filled: true,
      fillColor: theme.appColors.panelSurface,
      hintText: context.l10n.t('deviceGroupNameHint'),
      hintStyle: theme.textTheme.bodyMedium?.copyWith(
        color: scheme.onSurfaceVariant,
      ),
      errorMaxLines: 3,
      prefixIcon: const Icon(Icons.folder_outlined, size: 18),
      prefixIconConstraints: const BoxConstraints(minWidth: 42, minHeight: 40),
      contentPadding: const EdgeInsets.fromLTRB(0, 9, 12, 9),
      border: border,
      enabledBorder: border.copyWith(
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      focusedBorder: border.copyWith(
        borderSide: BorderSide(
          color: scheme.primary,
          width: AppThemeSizes.strongBorderWidth,
        ),
      ),
    );
  }
}
