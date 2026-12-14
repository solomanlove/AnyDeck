import 'package:any_deck/app/theme/app_theme.dart';

import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/l10n/app_localizations.dart';
import '../../core/network/port_forward_command.dart';
import '../../core/providers/app_providers.dart';
import '../../core/providers/network_providers.dart';

/// 新建指定设备的端口规则；[isForward] 为 true 时创建电脑到设备的正向映射。
class AddPortForwardDialog extends ConsumerStatefulWidget {
  const AddPortForwardDialog({
    super.key,
    required this.deviceId,
    this.isForward = false,
  });

  final String deviceId;
  final bool isForward;

  @override
  ConsumerState<AddPortForwardDialog> createState() =>
      _AddPortForwardDialogState();
}

class _AddPortForwardDialogState extends ConsumerState<AddPortForwardDialog> {
  final _devicePortController = TextEditingController(text: '8081');
  final _localPortController = TextEditingController(text: '8081');
  final _presetNameController = TextEditingController();
  bool _saveAsPreset = false;
  bool _autoApplyOnConnect = false;
  bool _submitting = false;

  @override
  void dispose() {
    _devicePortController.dispose();
    _localPortController.dispose();
    _presetNameController.dispose();
    super.dispose();
  }

  void _applyQuickPreset(String name, String port) {
    setState(() {
      _devicePortController.text = port;
      _localPortController.text = port;
      if (_saveAsPreset && _presetNameController.text.isEmpty) {
        _presetNameController.text = name;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primaryColor = theme.colorScheme.primary;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      backgroundColor: Theme.of(context).appColors.panelSurface,
      surfaceTintColor: Colors.transparent,
      child: Container(
        width: 440,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 顶部图标与标题
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.swap_horiz, color: primaryColor, size: 32),
                  const SizedBox(width: 12),
                  Text(
                    context.l10n.t(widget.isForward
                        ? 'addForwardPort'
                        : 'addReversePortForward'),
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                context.l10n.t(widget.isForward
                    ? 'addForwardPortDesc'
                    : 'addPortForwardDesc'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              Divider(color: theme.colorScheme.outlineVariant),
              const SizedBox(height: 16),

              // 端口输入行
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // 设备端口
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.l10n.t('devicePort'),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _devicePortController,
                          keyboardType: TextInputType.number,
                          style: const TextStyle(fontWeight: FontWeight.w500),
                          decoration: _inputDecoration(
                            theme,
                            primaryColor,
                            '8081',
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 12, right: 12, top: 24),
                    child: Icon(
                      widget.isForward
                          ? CupertinoIcons.arrow_left
                          : CupertinoIcons.arrow_right,
                      color: theme.colorScheme.onSurfaceVariant,
                      size: 20,
                    ),
                  ),
                  // 本地端口
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.l10n.t('localPort'),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _localPortController,
                          keyboardType: TextInputType.number,
                          style: const TextStyle(fontWeight: FontWeight.w500),
                          decoration: _inputDecoration(
                            theme,
                            primaryColor,
                            '8081',
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // 快捷预设
              if (!widget.isForward) ...[
                Text(
                  context.l10n.t('quickPresets'),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _quickPresetButton('React Native', '8081', theme),
                    const SizedBox(width: 10),
                    _quickPresetButton('Flutter', '8080', theme),
                    const SizedBox(width: 10),
                    _quickPresetButton('Expo', '19000', theme),
                  ],
                ),
              ],
              const SizedBox(height: 20),
              Divider(color: theme.colorScheme.outlineVariant),
              const SizedBox(height: 16),

              // 保存为预设复选框
              if (!widget.isForward) ...[
                _customCheckbox(
                  value: _saveAsPreset,
                  onChanged: (val) {
                    setState(() {
                      _saveAsPreset = val;
                      if (val && _presetNameController.text.isEmpty) {
                        _presetNameController.text =
                            'Preset ${_devicePortController.text}';
                      }
                    });
                  },
                  label: context.l10n.t('saveAsPreset'),
                  theme: theme,
                  primaryColor: primaryColor,
                ),

                // 预设高级选项（带平滑大小动画）
                AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeInOut,
                  child: _saveAsPreset
                      ? Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TextField(
                                controller: _presetNameController,
                                style: const TextStyle(fontSize: 14),
                                decoration: _inputDecoration(
                                  theme,
                                  primaryColor,
                                  context.l10n.t('presetNameOptional'),
                                ),
                              ),
                              const SizedBox(height: 16),
                              _customCheckbox(
                                value: _autoApplyOnConnect,
                                onChanged: (val) =>
                                    setState(() => _autoApplyOnConnect = val),
                                label: context.l10n.t('autoApplyOnConnect'),
                                theme: theme,
                                primaryColor: primaryColor,
                              ),
                            ],
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
              const SizedBox(height: 28),

              // 底部操作按钮
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // 取消按钮
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 14,
                      ),
                      backgroundColor:
                          theme.colorScheme.surfaceContainerHighest,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      context.l10n.t('cancel'),
                      style: TextStyle(
                        color: theme.colorScheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  // 添加按钮
                  TextButton(
                    onPressed: _submitting ? null : () async {
                      final devPort = _devicePortController.text.trim();
                      final locPort = _localPortController.text.trim();
                      final devicePort = int.tryParse(devPort.startsWith('tcp:')
                          ? devPort.substring(4) : devPort);
                      final localPort = int.tryParse(locPort.startsWith('tcp:')
                          ? locPort.substring(4) : locPort);
                      if (devicePort == null || devicePort < 1 || devicePort > 65535 ||
                          localPort == null || localPort < 1 || localPort > 65535) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content: Text(context.l10n.t('portForwardInvalidPort')),
                        ));
                        return;
                      }
                      setState(() => _submitting = true);

                      final adb = ref.read(adbServiceProvider);
                      final fullDevPort = devPort.startsWith('tcp:')
                          ? devPort
                          : 'tcp:$devPort';
                      final fullLocPort = locPort.startsWith('tcp:')
                          ? locPort
                          : 'tcp:$locPort';

                      final isHarmony = ref
                          .read(deviceRegistryProvider)
                          .any((d) => d.id == widget.deviceId && d.isHarmony);
                      final hdc = isHarmony ? ref.read(hdcServiceProvider) : null;
                      final result = widget.isForward
                          ? await PortForwardCommand.addForward(adb, hdc,
                              deviceId: widget.deviceId, isHarmony: isHarmony,
                              localPort: localPort, devicePort: devicePort)
                          : await PortForwardCommand.run(adb, hdc,
                              deviceId: widget.deviceId, isHarmony: isHarmony,
                              reverseArgs: [fullDevPort, fullLocPort]);
                      if (result.isSuccess) {
                        // 强制刷新列表
                        ref.invalidate(
                          widget.isForward
                              ? activeForwardPortsProvider(widget.deviceId)
                              : activePortForwardsProvider(widget.deviceId),
                        );

                        // 如果勾选了保存为预设
                        if (!widget.isForward && _saveAsPreset) {
                          final name =
                              _presetNameController.text.trim().isNotEmpty
                              ? _presetNameController.text.trim()
                              : 'Preset $devPort';
                          final preset = PortForwardPreset(
                            name: name,
                            devicePort: devPort,
                            localPort: locPort,
                            autoApply: _autoApplyOnConnect,
                          );
                          await ref
                              .read(portForwardPresetsProvider.notifier)
                              .savePreset(preset);
                        }

                        if (context.mounted) {
                          Navigator.of(context).pop();
                        }
                      } else {
                        // 如果执行失败，在弹窗外显示错误（使用 context 提供的 SnackBar 或者其他提示）
                        // 在此我们也可以直接抛出错误或更新 UI 提示。
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                  '${context.l10n.t(widget.isForward ? 'forwardFailed' : 'reverseFailed')}: ${result.message}',
                              ),
                              backgroundColor: Colors.red,
                            ),
                          );
                        }
                      }
                      if (mounted) setState(() => _submitting = false);
                    },
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 14,
                      ),
                      backgroundColor: primaryColor,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      context.l10n.t('add'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _quickPresetButton(String title, String port, ThemeData theme) {
    return Expanded(
      child: GestureDetector(
        onTap: () => _applyQuickPreset(title, port),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  port,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _customCheckbox({
    required bool value,
    required ValueChanged<bool> onChanged,
    required String label,
    required ThemeData theme,
    required Color primaryColor,
  }) {
    return GestureDetector(
      onTap: () => onChanged(!value),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                color: value ? primaryColor : theme.colorScheme.outlineVariant,
              ),
              child: value
                  ? const Icon(Icons.check, size: 16, color: Colors.white)
                  : null,
            ),
            const SizedBox(width: 10),
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _inputDecoration(
    ThemeData theme,
    Color focusedColor,
    String hint,
  ) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
        color: theme.colorScheme.onSurfaceVariant,
        fontSize: 14,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      filled: true,
      fillColor: theme.appColors.sunkenSurface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: focusedColor, width: 2),
      ),
    );
  }
}
