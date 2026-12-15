import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../settings/app_settings_controller.dart';
import '../../theme/app_theme.dart';
import 'mirror_toolbar_button.dart';

/// 在投屏工具栏的手动粘贴按钮旁切换电脑输入法同步，所有投屏窗口共享该偏好。
///
/// 由投屏窗口传入 [isHarmony] 区分输入通道，只有 Android 显示剪贴板提示。
class MirrorInputSyncButton extends ConsumerWidget {
  const MirrorInputSyncButton({super.key, required this.isHarmony});

  final bool isHarmony;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(
      appSettingsProvider.select((settings) => settings.mirrorInputSync),
    );
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return Semantics(
      toggled: enabled,
      child: MirrorToolbarButton(
        icon: Icon(
          enabled ? Icons.keyboard_outlined : Icons.keyboard_hide_outlined,
          size: 17,
          color: enabled
              ? theme.colorScheme.primary
              : theme.appColors.toolbarForeground,
        ),
        tooltip: [
          l10n.t(enabled ? 'mirrorInputSyncOn' : 'mirrorInputSyncOff'),
          l10n.t('mirrorInputSyncHint'),
          if (!isHarmony) l10n.t('mirrorInputSyncClipboard'),
        ].join('\n'),
        onPressed: () =>
            ref.read(appSettingsProvider.notifier).setMirrorInputSync(!enabled),
      ),
    );
  }
}
