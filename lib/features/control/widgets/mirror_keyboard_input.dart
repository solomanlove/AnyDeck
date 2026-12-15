import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/settings/app_settings_controller.dart';
import '../../../app/theme/app_theme_sizes.dart';
import '../../../app/widget/app_toast.dart';
import '../controller/mirror_input_controller.dart';

/// 投屏工具栏和键盘共享输入提示，正常选词不弹出消息。
void showMirrorInputNotice(BuildContext context, MirrorInputNotice? notice) {
  if (notice == null) return;
  AppToast.show(
    context,
    context.l10n.t(notice.key),
    type: switch (notice) {
      MirrorInputNotice.empty => AppToastType.warning,
      MirrorInputNotice.manualPaste => AppToastType.info,
      _ => AppToastType.error,
    },
  );
}

/// 将投屏画面和叠加层 [children] 与电脑输入法放在同一焦点区域。
///
/// 用 [input] 发送已确认的文本和控制键。[isFullScreen] 时按 ESC 调用
/// [onEscapePressed]。每个投屏会话用独立的 key，避免重连后延续上次的拼音。
class MirrorKeyboardInput extends ConsumerStatefulWidget {
  const MirrorKeyboardInput({
    super.key,
    required this.input,
    required this.children,
    this.isFullScreen = false,
    this.onEscapePressed,
  });

  final MirrorInputController input;
  final List<Widget> children;
  final bool isFullScreen;
  final VoidCallback? onEscapePressed;

  @override
  ConsumerState<MirrorKeyboardInput> createState() =>
      _MirrorKeyboardInputState();
}

class _MirrorKeyboardInputState extends ConsumerState<MirrorKeyboardInput> {
  static final _syncInput = appSettingsProvider.select(
    (s) => s.mirrorInputSync,
  );
  final _focus = FocusNode(debugLabel: 'embedded_scrcpy_viewer');
  final _keyboard = FocusNode(debugLabel: 'mirror_physical_keyboard');
  final _text = TextEditingController();
  final _imeKeys = <LogicalKeyboardKey>{};
  final _pending = StringBuffer();
  bool _sending = false;
  bool _interceptingEscape = false;
  Offset _anchor = Offset.zero;
  int _focusGeneration = 0;

  bool get _canSend =>
      mounted &&
      _keyboard.hasFocus &&
      !widget.input.blocked &&
      (ModalRoute.isCurrentOf(context) ?? true);

  bool get _composing {
    final range = _text.value.composing;
    return range.isValid && !range.isCollapsed;
  }

  @override
  void initState() {
    super.initState();
    _keyboard.addListener(_onFocusChanged);
    _text.addListener(_onTextChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          !widget.input.blocked &&
          (ModalRoute.isCurrentOf(context) ?? true)) {
        _requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _pending.clear();
    _focus.dispose();
    _keyboard.dispose();
    _text.dispose();
    super.dispose();
  }

  void _requestFocus() =>
      (ref.read(_syncInput) ? _focus : _keyboard).requestFocus();

  void _onFocusChanged() {
    if (!_keyboard.hasFocus) _discardInput();
  }

  /// 失焦或切换输入模式时丢弃预编辑、排队文字和仍在读取的粘贴请求。
  void _discardInput() {
    _focusGeneration++;
    _imeKeys.clear();
    _pending.clear();
    _interceptingEscape = false;
    // EditableText 失焦会清除 composing 标记，此时拼音不能当作上屏文本发送。
    if (_text.text.isNotEmpty) _text.clear();
  }

  void _onTextChanged() {
    final text = _text.text;
    if (text.isEmpty) return;
    if (!_canSend || !ref.read(_syncInput)) {
      _text.clear();
      return;
    }
    if (_composing) return;
    _text.clear();
    unawaited(_sendText(text));
  }

  Future<void> _sendText(String text) async {
    // HDC 输入可能等待设备响应，期间的连续上屏合并为下一段，避免并发命令乱序。
    _pending.write(text);
    if (_sending) return;
    _sending = true;
    try {
      while (_pending.isNotEmpty && _canSend) {
        final batch = _pending.toString();
        _pending.clear();
        final notice = await widget.input.sendText(batch);
        if (mounted) showMirrorInputNotice(context, notice);
      }
    } finally {
      _pending.clear();
      _sending = false;
    }
  }

  Future<void> _paste() async {
    final generation = _focusGeneration;
    final notice = await widget.input.paste(
      isCurrent: () => generation == _focusGeneration && _canSend,
    );
    if (mounted) showMirrorInputNotice(context, notice);
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (!_canSend) return KeyEventResult.ignored;
    final key = event.logicalKey;
    // 选词的空格、回车、退格和 ESC 交给系统输入法。确认后才到达的抬起事件也不能转发。
    if (_composing || _imeKeys.contains(key)) {
      if (event is KeyDownEvent) _imeKeys.add(key);
      if (event is KeyUpEvent) _imeKeys.remove(key);
      return KeyEventResult.skipRemainingHandlers;
    }
    final keyboard = HardwareKeyboard.instance;
    if (key == LogicalKeyboardKey.keyV &&
        (keyboard.isMetaPressed || keyboard.isControlPressed)) {
      if (event is KeyDownEvent) unawaited(_paste());
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      if (event is KeyDownEvent && widget.isFullScreen) {
        _interceptingEscape = true;
        widget.onEscapePressed?.call();
      }
      if (_interceptingEscape) {
        if (event is KeyUpEvent) _interceptingEscape = false;
        return KeyEventResult.handled;
      }
    }
    final syncInput = ref.read(_syncInput);
    final result = widget.input.sendKey(event, syncInput: syncInput);
    if (syncInput || result != KeyEventResult.ignored) return result;
    final character = widget.input.harmonyKeyText(event);
    if (character == null) return KeyEventResult.ignored;
    unawaited(_sendText(character));
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final syncInput = ref.watch(_syncInput);
    ref.listen(_syncInput, (_, _) {
      _discardInput();
      // 其他窗口切换偏好时，只有正在输入的投屏画面才移交焦点。
      if (_canSend) _requestFocus();
    });
    // Texture 和 TextField 属于同一个点击区域，点击手机输入框不会触发桌面端的外部失焦。
    return TextFieldTapRegion(
      groupId: _focus,
      child: Listener(
        onPointerDown: (event) {
          if (widget.input.blocked) return;
          // 点击另一个手机输入框未必会让 Flutter 失焦，放弃上一处尚未提交的内容。
          _focusGeneration++;
          _pending.clear();
          if (_composing) _text.clear();
          _requestFocus();
          setState(() => _anchor = event.localPosition);
        },
        child: Stack(
          children: [
            ...widget.children,
            Positioned.fill(
              child: IgnorePointer(
                child: Focus(
                  focusNode: _keyboard,
                  canRequestFocus: !widget.input.blocked,
                  skipTraversal: true,
                  onKeyEvent: _handleKeyEvent,
                  // macOS 的只读 TextField 仍会连接输入法，关闭时只保留物理键盘焦点。
                  child: syncInput
                      ? _buildCompositionField(context)
                      : const SizedBox.expand(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 仅在组词时显示预编辑内容，让系统候选窗跟随最后一次点击，画面仍可接收鼠标。
  Widget _buildCompositionField(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.clamp(0.0, 200.0);
        final left = _anchor.dx.clamp(0.0, constraints.maxWidth - width);
        final top = (_anchor.dy.clamp(0.0, constraints.maxHeight) - 48).clamp(
          0.0,
          constraints.maxHeight,
        );
        return Padding(
          padding: EdgeInsets.only(left: left, top: top),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: ValueListenableBuilder(
                valueListenable: _text,
                builder: (_, value, child) => Opacity(
                  opacity: _composing && !widget.input.blocked ? 1 : 0,
                  child: child,
                ),
                child: TextField(
                  groupId: _focus,
                  controller: _text,
                  focusNode: _focus,
                  enabled: !widget.input.blocked,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: colors.surface,
                    contentPadding: AppThemeSizes.searchFieldContentPadding,
                    border: const OutlineInputBorder(
                      borderRadius: AppThemeSizes.radiusMedium,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
