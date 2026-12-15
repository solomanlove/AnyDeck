import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../features/control/controller/mirror_input_controller.dart';
import '../../../features/control/whiteboard/mirror_whiteboard_controller.dart';
import '../../../features/control/widgets/mirror_keyboard_input.dart';
import '../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';
import 'mirror_toolbar_button.dart';
import 'mirror_window_controller.dart';

/// 将电脑剪贴板文本输入 [deviceId] 对应的手机。
/// 在投屏工具栏传入窗口 [controller] 决定平台通道，绘制 [whiteboard] 时暂停输入。
class MirrorClipboardInputButton extends ConsumerWidget {
  const MirrorClipboardInputButton({
    super.key,
    required this.deviceId,
    required this.controller,
    this.whiteboard,
  });

  final String deviceId;
  final MirrorWindowController controller;
  final MirrorWhiteboardController? whiteboard;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MirrorToolbarButton(
      icon: Text(
        'T',
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: Theme.of(context).appColors.toolbarForeground,
        ),
      ),
      tooltip: context.l10n.t(
        controller.isIos || controller.isHarmony
            ? 'getClipboardInput'
            : 'mirrorAndroidTextInput',
      ),
      shortcut: MirrorShortcut.inputClipboard,
      onPressed: () async {
        final input = MirrorInputController(
          ref,
          deviceId,
          isIos: controller.isIos,
          isHarmony: controller.isHarmony,
          whiteboard: whiteboard,
        );
        final notice = await input.paste(
          isCurrent: () =>
              context.mounted && (ModalRoute.isCurrentOf(context) ?? true),
        );
        if (context.mounted) showMirrorInputNotice(context, notice);
      },
    );
  }
}
