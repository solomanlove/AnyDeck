import 'dart:async';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/widget/app_toast.dart';
import '../../../core/airplay/airplay_server_service.dart';

/// 投屏接收端名称编辑组件，供设置页及接收管理页的 AirPlay 与 DLNA 共用。
///
/// 用途：在“设置 -> 投屏设置”中展示并修改手机投屏设备列表中的接收端名称。
/// 参数说明：
/// - [value]: 当前保存的接收端名称。
/// - [publishedName]: 已确认的广播名，未发布时传空，展示时优先于配置名。
/// - [defaultName]: 空白输入和恢复默认时使用的名称。
/// - [onChanged]: 名称提交变更时的持久化回调。
/// - [resetTooltip]: 恢复默认名称按钮的悬停提示文案。
/// - [onApplied]: 提交后需要执行的协议专属操作。
///
/// 用法示例：
/// ```dart
/// ReceiverNameSettingField(
///   value: settings.airplayServerName,
///   defaultName: settings.defaultAirplayReceiverName,
///   resetTooltip: '恢复默认',
///   onChanged: controller.setAirplayServerName,
/// )
/// ```
class ReceiverNameSettingField extends ConsumerStatefulWidget {
  /// 输入框与下方提示共用宽度，不包含左侧恢复默认按钮。
  static const double inputWidth = 200;

  const ReceiverNameSettingField({
    super.key,
    required this.value,
    this.publishedName,
    required this.defaultName,
    required this.onChanged,
    required this.resetTooltip,
    this.onApplied,
  });

  /// 当前配置的接收端名称
  final String value;
  final String? publishedName;

  String get displayName => publishedName ?? value;

  /// 空白输入时恢复的默认名称
  final String defaultName;

  /// 提交新名称时的回调
  final FutureOr<void> Function(String name) onChanged;

  /// 恢复默认按钮提示文案
  final String resetTooltip;

  /// 提交后的协议专属处理
  final FutureOr<void> Function(WidgetRef ref, String name)? onApplied;

  @override
  ConsumerState<ReceiverNameSettingField> createState() =>
      _ReceiverNameSettingFieldState();
}

class _ReceiverNameSettingFieldState
    extends ConsumerState<ReceiverNameSettingField> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  bool _isSaving = false;
  String? _lastCommittedName;
  late String _displayedName;

  @override
  void initState() {
    super.initState();
    _displayedName = widget.displayName;
    _controller = TextEditingController(text: _displayedName);
    _focusNode = FocusNode()..addListener(_handleFocusChange);
  }

  @override
  void didUpdateWidget(covariant ReceiverNameSettingField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value) _lastCommittedName = null;
    // 广播异步更新时保留正在输入的草稿，未编辑则立即跟随实际名称。
    if (widget.displayName != oldWidget.displayName &&
        (!_focusNode.hasFocus || _controller.text == _displayedName)) {
      _syncDisplayName();
    }
  }

  void _syncDisplayName() {
    _displayedName = widget.displayName;
    if (_controller.text != _displayedName) _controller.text = _displayedName;
  }

  @override
  void dispose() {
    _focusNode.removeListener(_handleFocusChange);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _handleFocusChange() {
    if (!_focusNode.hasFocus) {
      _commit(_controller.text);
    }
  }

  Future<void> _commit(String raw, {bool reset = false}) async {
    if (_isSaving) return;
    final trimmed = raw.trim();
    final resolved = trimmed.isEmpty ? widget.defaultName : trimmed;
    // 仅点击或复制后失焦时，不能把广播短码或旧会话名称写回原始配置。
    if ((!reset && (trimmed == _displayedName || trimmed == widget.displayName)) ||
        resolved == widget.value || resolved == _lastCommittedName) {
      _syncDisplayName();
      return;
    }
    setState(() => _isSaving = true);
    try {
      await widget.onChanged(resolved);
      _lastCommittedName = resolved;
      if (mounted) await widget.onApplied?.call(ref, resolved);
    } catch (_) {
      _lastCommittedName = null;
      if (mounted) {
        AppToast.show(context, context.l10n.t('receiverNameSaveFailed'),
            isError: true);
      }
    } finally {
      if (mounted) {
        _syncDisplayName();
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isCustom = widget.value != widget.defaultName;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isCustom) ...[
          Tooltip(
            message: widget.resetTooltip,
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: _isSaving ? null : () => _commit(widget.defaultName, reset: true),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(
                  CupertinoIcons.refresh,
                  size: 14,
                  color: isDark ? Colors.white54 : const Color(0xFF64748B),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
        ],
        SizedBox(
          width: ReceiverNameSettingField.inputWidth,
          height: 32,
          child: TextField(
            enabled: !_isSaving,
            controller: _controller,
            focusNode: _focusNode,
            onSubmitted: _commit,
            style: TextStyle(
              fontSize: 13,
              color: isDark ? Colors.white : const Color(0xFF1E293B),
            ),
            decoration: InputDecoration(
              isDense: true,
              hintText: widget.defaultName,
              hintStyle: TextStyle(
                fontSize: 13,
                color: isDark ? Colors.white38 : const Color(0xFF94A3B8),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 7,
              ),
              filled: true,
              fillColor: isDark
                  ? Colors.white.withValues(alpha: 0.04)
                  : Colors.white,
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.12)
                      : const Color(0xFFE2E8F0),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(
                  color: theme.colorScheme.primary,
                  width: 1.2,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// AirPlay 空闲广播时以新名称重新发布，不影响正在镜像或播放视频的 iPhone。
Future<void> restartAirplayBroadcastIfIdle(WidgetRef ref, String name) async {
  final session = ref.read(airplaySessionProvider);
  if (session != null &&
      !session.hasAnyMirroring &&
      !session.isVideoPlaying &&
      session.hasAnyBroadcasting) {
    await ref.read(airplaySessionProvider.notifier).startServer();
  }
}
