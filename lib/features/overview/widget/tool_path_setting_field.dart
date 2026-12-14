import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/app_theme_sizes.dart';
import '../../../app/widget/settings_group.dart';
import '../../../core/process/tool_path_settings.dart';
import 'tool_path_availability_badge.dart';

/// 核心 CLI 路径编辑器，负责输入和文件选择，不承担持久化与命令执行。
///
/// [toolName] 用于稳定的控件标识；[value] 是已保存的自定义路径，空值表示自动查找。
/// [resolvedPath] 展示当前实际使用的路径；[onChanged] 保存或以空值恢复默认。
/// 点击重新检测时先调用 [onRecheck] 刷新解析路径，再校验文件。固定路径可省略回调。
/// [onOpen] 打开当前工具目录，参数为 true 时打开终端；[pickFile] 可替换文件选择器。
class ToolPathSettingField extends StatefulWidget {
  const ToolPathSettingField({
    super.key,
    required this.toolName,
    required this.value,
    required this.resolvedPath,
    required this.onChanged,
    required this.onOpen,
    this.onRecheck,
    this.pickFile,
  });

  final String toolName;
  final String value;
  final String resolvedPath;
  final Future<void> Function(String path) onChanged;
  final Future<void> Function(bool terminal) onOpen;
  final Future<void> Function()? onRecheck;
  final Future<String?> Function()? pickFile;

  @override
  State<ToolPathSettingField> createState() => _ToolPathSettingFieldState();
}

class _ToolPathSettingFieldState extends State<ToolPathSettingField> {
  late final TextEditingController _controller;
  bool _busy = false;
  bool _editing = false;
  int _availabilityRevision = 0;
  String? _errorKey;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
  }

  @override
  void didUpdateWidget(covariant ToolPathSettingField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value) {
      _controller.text = widget.value;
      _errorKey = null;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 路径操作共用防重门控，完成后刷新可用性；固定路径可直接重新校验。
  Future<void> _perform(Future<void> Function()? operation) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _errorKey = null;
    });
    try {
      await operation?.call();
    } on ToolPathValidationException catch (error) {
      if (mounted) setState(() => _errorKey = error.code);
    } catch (_) {
      if (mounted) setState(() => _errorKey = 'toolPathSaveFailed');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _availabilityRevision++;
        });
      }
    }
  }

  Future<void> _save(String value) => _perform(() async {
    final path = value.trim();
    await widget.onChanged(path);
    if (!mounted) return;
    _controller.text = path;
    _editing = false; // 仅成功时收起，失败时保留输入与校验提示。
  });

  /// 每次打开或取消都以已保存值为准，未提交的文件选择只属于本次编辑。
  void _toggleEditing() {
    setState(() {
      _controller.text = widget.value;
      _errorKey = null;
      _editing = !_editing;
    });
  }

  Future<void> _choose() => _perform(() async {
    final path = widget.pickFile != null
        ? await widget.pickFile!()
        : (await openFile())?.path;
    if (path != null && mounted) _controller.text = path;
  });

  @override
  Widget build(BuildContext context) => ToolPathAvailabilityBadge(
    toolName: widget.toolName,
    resolvedPath: widget.resolvedPath,
    revision: _availabilityRevision,
    builder: _buildEditor,
  );

  /// 徽标和目录操作共用检测结果；仅已确认可用的当前路径允许打开。
  Widget _buildEditor(BuildContext context, bool? available, Widget badge) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final title = l10n.t('toolPathTitle-${widget.toolName}');
    return SettingsSectionCard(
      title: title,
      titleHelp: l10n.t('toolPathImpact-${widget.toolName}'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _pathSummary(context, available, badge),
              if (_editing) ...[
                Divider(height: 20, color: colors.outlineVariant),
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 4, 4, 4),
                  child: _editForm(context),
                ),
              ] else if (_errorKey != null)
                Text(l10n.t(_errorKey!), style: TextStyle(color: colors.error)),
            ],
          ),
        ),
      ],
    );
  }

  /// 缺失时在路径原位展示警告和重检，避免把未解析的命令名当成路径。
  Widget _missingPath(BuildContext context, Widget badge) {
    final theme = Theme.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        badge,
        TextButton.icon(
          key: ValueKey('tool-recheck-${widget.toolName}'),
          onPressed: _busy ? null : () => _perform(widget.onRecheck),
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 36),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            textStyle: theme.textTheme.labelLarge,
          ),
          icon: const Icon(Icons.refresh_rounded, size: 16),
          label: Text(context.l10n.t('adbRecheck')),
        ),
      ],
    );
  }

  /// 检测通过后才标记路径可用。
  Widget _resolvedPath(BuildContext context, bool? available) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      children: [
        Icon(
          available == true
              ? Icons.check_circle_outline_rounded
              : Icons.insert_drive_file_outlined,
          size: 18,
          color: available == true ? colors.primary : colors.onSurfaceVariant,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: SelectableText(
            widget.resolvedPath,
            key: ValueKey('tool-current-${widget.toolName}'),
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 13,
              height: 1.45,
            ),
          ),
        ),
      ],
    );
  }

  /// 窄窗下状态区保持左对齐，目录和编辑操作移到下一行。
  Widget _pathSummary(BuildContext context, bool? available, Widget badge) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final path = available == false
        ? _missingPath(context, badge)
        : _resolvedPath(context, available);
    final controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _directoryAction(context, available, terminal: false),
        _directoryAction(context, available, terminal: true),
        SizedBox(
          height: 16,
          child: VerticalDivider(width: 20, color: colors.outlineVariant),
        ),
        Flexible(
          child: TextButton.icon(
            key: ValueKey('tool-edit-${widget.toolName}'),
            onPressed: _busy ? null : _toggleEditing,
            style: TextButton.styleFrom(
              foregroundColor: colors.onSurface,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              minimumSize: const Size(0, 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: theme.textTheme.labelLarge,
            ),
            icon: Icon(_editing ? Icons.close : Icons.edit_outlined, size: 16),
            label: Text(context.l10n.t(_editing ? 'cancel' : 'toolPathEdit')),
          ),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 440) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Align(alignment: Alignment.centerLeft, child: path),
              const SizedBox(height: 6),
              controls,
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: path),
            const SizedBox(width: 12),
            controls,
          ],
        );
      },
    );
  }

  /// 仅在用户编辑时创建输入框和提交操作。
  Widget _editForm(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final secondary = colors.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: ValueKey('tool-path-${widget.toolName}'),
          controller: _controller,
          autofocus: true,
          enabled: !_busy,
          style: theme.textTheme.bodyMedium,
          autocorrect: false,
          enableSuggestions: false,
          onSubmitted: _save,
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 14,
            ),
            labelStyle: theme.textTheme.bodyMedium?.copyWith(color: secondary),
            labelText: l10n.t('toolPathExecutable'),
            hintText: l10n.t('toolPathPlaceholder'),
            errorText: _errorKey == null ? null : l10n.t(_errorKey!),
            errorMaxLines: 3,
            border: const OutlineInputBorder(
              borderRadius: AppThemeSizes.radiusMedium,
            ),
          ),
        ),
        const SizedBox(height: 12),
        OverflowBar(
          alignment: MainAxisAlignment.spaceBetween,
          overflowAlignment: OverflowBarAlignment.end,
          overflowSpacing: 6,
          spacing: 8,
          children: [
            OutlinedButton.icon(
              key: ValueKey('tool-choose-${widget.toolName}'),
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.onSurface,
                side: BorderSide(color: colors.outlineVariant),
              ),
              onPressed: _busy ? null : _choose,
              icon: const Icon(Icons.folder_open_outlined, size: 18),
              label: Text(l10n.t('toolPathChoose')),
            ),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              children: [
                TextButton(
                  key: ValueKey('tool-reset-${widget.toolName}'),
                  style: TextButton.styleFrom(foregroundColor: secondary),
                  onPressed: _busy || widget.value.isEmpty
                      ? null
                      : () => _save(''),
                  child: Text(l10n.t('toolPathReset')),
                ),
                FilledButton(
                  key: ValueKey('tool-save-${widget.toolName}'),
                  onPressed: _busy ? null : () => _save(_controller.text),
                  child: Text(l10n.t('save')),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  /// 用本地化提示标明图标用途，检测完成前禁用目录操作。
  Widget _directoryAction(
    BuildContext context,
    bool? available, {
    required bool terminal,
  }) {
    final action = terminal ? 'terminal' : 'directory';
    final label = context.l10n.t(
      terminal ? 'toolPathOpenTerminal' : 'toolPathOpenDirectory',
    );
    return Tooltip(
      message: label,
      child: TextButton(
        key: ValueKey('tool-open-$action-${widget.toolName}'),
        style: TextButton.styleFrom(
          foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
          minimumSize: const Size.square(36),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: const RoundedRectangleBorder(
            borderRadius: AppThemeSizes.radiusMedium,
          ),
        ),
        onPressed: _busy || available != true
            ? null
            : () => _perform(() => widget.onOpen(terminal)),
        child: Icon(
          terminal ? Icons.terminal_outlined : Icons.folder_outlined,
          size: 18,
        ),
      ),
    );
  }
}
