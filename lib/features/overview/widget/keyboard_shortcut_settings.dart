import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/settings/app_settings_controller.dart';
import '../../../app/shortcuts/main_window_hot_key.dart';
import '../../../app/shortcuts/mirror_shortcut.dart';
import '../../../app/shortcuts/window_shortcut.dart';
import '../../../app/widget/app_toast.dart';
import 'keyboard_shortcut_recorder.dart';

/// 快捷键内容分组，标题和 Card 由设置页统一提供。
enum KeyboardShortcutGroup { general, mirroring }

/// 设置页的通用与投屏快捷键列表，嵌入已有设置分组卡片使用。
/// 按键录入、禁用和恢复默认均通过 AppSettingsController 持久化。
class KeyboardShortcutSettings extends ConsumerWidget {
  /// [group] 指定单个分组时仅渲染内容，由外部展示分组标题；为空时保留完整列表。
  const KeyboardShortcutSettings({super.key, this.group});

  final KeyboardShortcutGroup? group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shortcuts = ref.watch(
      appSettingsProvider.select((s) => s.mirrorShortcuts),
    );
    final mainBinding = ref.watch(
      appSettingsProvider.select((s) => s.mainWindowBinding),
    );
    final failed = ref.watch(
      appSettingsProvider.select((s) => s.hotKeyRegistrationFailed),
    );
    final isMacOS = defaultTargetPlatform == TargetPlatform.macOS;

    final windowShortcuts = ref.watch(
      appSettingsProvider.select((s) => s.windowShortcuts),
    );
    final mirrorHint = context.l10n.t('shortcutMirrorHint');
    return Padding(
      // 首行下方的 8 加上按键行顶部的 4，与卡片顶部留白一致。
      padding: group == KeyboardShortcutGroup.mirroring
          ? const EdgeInsets.fromLTRB(16, 12, 16, 16)
          : const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (group != KeyboardShortcutGroup.mirroring) ...[
            if (group == null)
              Text(
                context.l10n.t('shortcutGeneral'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
            _ShortcutRow(
              label: context.l10n.t(
                failed
                    ? 'hotKeyUnavailable'
                    : MainWindowHotKey.isGlobal(mainBinding)
                    ? 'globalMainWindowShortcut'
                    : 'mainWindowShortcut',
              ),
              control: OutlinedButton(
                key: const ValueKey('shortcut-main-window'),
                onPressed: () => _editMain(context, ref),
                child: Text(
                  mainBinding.isEnabled
                      ? mainBinding.label()
                      : context.l10n.t('shortcutDisabled'),
                ),
              ),
            ),
            for (final action in WindowShortcut.values)
              _ShortcutRow(
                label: context.l10n.t(action.labelKey),
                control: OutlinedButton(
                  key: ValueKey('shortcut-window-${action.name}'),
                  onPressed: () => _editWindow(context, ref, action),
                  child: Text(
                    windowShortcuts.bindingFor(action).isEnabled
                        ? windowShortcuts.bindingFor(action).label()
                        : context.l10n.t('shortcutDisabled'),
                  ),
                ),
              ),
          ],
          if (group == null) const Divider(height: 24),
          if (group != KeyboardShortcutGroup.general) ...[
            if (group == null)
              Text(
                context.l10n.t('shortcutMirroring'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
            Row(
              children: [
                Expanded(
                  child: Tooltip(
                    message: mirrorHint,
                    excludeFromSemantics: true,
                    child: Text(
                      mirrorHint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                TextButton(
                  key: const ValueKey('shortcut-reset'),
                  onPressed: () =>
                      _save(context, ref, const MirrorShortcutSettings()),
                  child: Text(context.l10n.t('shortcutReset')),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final action in MirrorShortcut.values)
              _ShortcutRow(
                label: context.l10n.t(action.labelKey),
                control: OutlinedButton(
                  key: ValueKey('shortcut-${action.name}'),
                  onPressed: () => _editMirror(context, ref, action),
                  child: Text(
                    shortcuts.bindingFor(action).isEnabled
                        ? shortcuts.label(action, isMacOS: isMacOS)
                        : context.l10n.t('shortcutDisabled'),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  String? _conflictError(
    BuildContext context,
    WidgetRef ref,
    KeyboardShortcutBinding binding, {
    WindowShortcut? windowAction,
    MirrorShortcut? mirrorAction,
  }) {
    final conflict = ref
        .read(appSettingsProvider)
        .shortcutConflict(
          binding,
          windowAction: windowAction,
          mirrorAction: mirrorAction,
        );
    return conflict == null
        ? null
        : context.l10n
              .t('shortcutConflict')
              .replaceAll('{action}', context.l10n.t(conflict));
  }

  Future<void> _editWindow(
    BuildContext context,
    WidgetRef ref,
    WindowShortcut action,
  ) async {
    final binding = await showKeyboardShortcutRecorder(
      context: context,
      title: context.l10n.t(action.labelKey),
      current: ref.read(appSettingsProvider).windowShortcuts.bindingFor(action),
      defaultBinding: action.defaultBinding,
      validate: (binding) =>
          _conflictError(context, ref, binding, windowAction: action),
    );
    if (binding == null || !context.mounted) return;
    await _persist(
      context,
      () => ref
          .read(appSettingsProvider.notifier)
          .setWindowShortcuts(
            ref
                .read(appSettingsProvider)
                .windowShortcuts
                .withBinding(action, binding),
          ),
    );
  }

  Future<void> _editMirror(
    BuildContext context,
    WidgetRef ref,
    MirrorShortcut action,
  ) async {
    final binding = await showKeyboardShortcutRecorder(
      context: context,
      title: context.l10n.t(action.labelKey),
      current: ref.read(appSettingsProvider).mirrorShortcuts.bindingFor(action),
      defaultBinding: MirrorShortcutSettings.legacyBinding(action.defaultKey),
      validate: (binding) =>
          _conflictError(context, ref, binding, mirrorAction: action),
    );
    if (binding == null || !context.mounted) return;
    await _persist(
      context,
      () => ref
          .read(appSettingsProvider.notifier)
          .setMirrorShortcuts(
            ref
                .read(appSettingsProvider)
                .mirrorShortcuts
                .withBinding(action, binding),
          ),
    );
  }

  Future<void> _editMain(BuildContext context, WidgetRef ref) async {
    final binding = await showKeyboardShortcutRecorder(
      context: context,
      title: context.l10n.t('mainWindowShortcut'),
      current: ref.read(appSettingsProvider).mainWindowBinding,
      defaultBinding: MainWindowHotKey.defaultBinding,
      validate: (binding) => _conflictError(context, ref, binding),
    );
    if (binding == null || !context.mounted) return;
    await _persist(
      context,
      () =>
          ref.read(appSettingsProvider.notifier).setMainWindowShortcut(binding),
    );
  }

  Future<void> _save(
    BuildContext context,
    WidgetRef ref,
    MirrorShortcutSettings settings,
  ) => _persist(
    context,
    () => ref.read(appSettingsProvider.notifier).setMirrorShortcuts(settings),
  );

  Future<void> _persist(
    BuildContext context,
    Future<void> Function() save,
  ) async {
    try {
      await save();
    } catch (error) {
      if (context.mounted) {
        final message = error is ShortcutConflictException
            ? context.l10n
                  .t('shortcutConflict')
                  .replaceAll('{action}', context.l10n.t(error.labelKey))
            : error is HotKeyRegistrationException
            ? context.l10n.t('hotKeyUnavailable')
            : context.l10n.t('shortcutSaveFailed');
        AppToast.show(context, message, isError: true);
      }
    }
  }
}

/// 一行快捷键说明；标签可换行，右侧按键保持可读。
class _ShortcutRow extends StatelessWidget {
  const _ShortcutRow({required this.label, required this.control});

  final String label;
  final Widget control;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 16),
        Flexible(
          child: Align(alignment: Alignment.centerRight, child: control),
        ),
      ],
    ),
  );
}
