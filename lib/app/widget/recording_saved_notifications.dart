import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/modules/saved_recordings_provider.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';
import '../window/native_recording_events.dart';

/// 在窗口顶部展示每个已保存的录屏及其文件操作。
///
/// 将 [child] 设为窗口的 Navigator，使提示位于页面、设备菜单和批量弹窗之上。
/// 只有提示区域接收指针事件，切换页面或关闭弹窗后仍可以打开录屏。
class RecordingSavedNotifications extends StatelessWidget {
  const RecordingSavedNotifications({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Stack(fit: StackFit.expand, children: [child, const _SavedFiles()]);
}

class _SavedFiles extends ConsumerWidget {
  const _SavedFiles();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(nativeRecordingEventsProvider);
    final paths = ref.watch(savedRecordingsProvider);
    if (paths.isEmpty) return const SizedBox.shrink();
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 480,
            maxHeight: MediaQuery.sizeOf(context).height * .45,
          ),
          child: ListView.separated(
            shrinkWrap: true,
            primary: false,
            padding: EdgeInsets.zero,
            hitTestBehavior: HitTestBehavior.deferToChild,
            itemCount: paths.length,
            findItemIndexCallback: (key) {
              final index = paths.indexOf((key as ValueKey<String>).value);
              return index < 0 ? null : index;
            },
            separatorBuilder: (_, _) => const SizedBox(height: 4),
            itemBuilder: (_, index) =>
                _SavedFileCard(key: ValueKey(paths[index]), path: paths[index]),
          ),
        ),
      ),
    );
  }
}

/// 打开失败时保留路径和操作，允许用户重试或改为打开文件夹。
class _SavedFileCard extends ConsumerStatefulWidget {
  const _SavedFileCard({required super.key, required this.path});

  final String path;

  @override
  ConsumerState<_SavedFileCard> createState() => _SavedFileCardState();
}

class _SavedFileCardState extends ConsumerState<_SavedFileCard> {
  bool _opening = false;
  bool _failed = false;

  Future<void> _open({required bool folder}) async {
    if (_opening) return;
    setState(() {
      _opening = true;
      _failed = false;
    });
    final opened = await ref
        .read(savedRecordingsProvider.notifier)
        .open(widget.path, folder: folder);
    if (mounted) {
      setState(() {
        _opening = false;
        _failed = !opened;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = context.l10n;
    return Material(
      elevation: 2,
      color: theme.appColors.panelSurface,
      shape: RoundedRectangleBorder(
        borderRadius: AppThemeSizes.radiusLarge,
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            // 两侧使用相同的操作区域，关闭按钮不会推偏标题。
            Row(
              children: [
                SizedBox.square(
                  dimension: 32,
                  child: Icon(
                    Icons.check_circle_outline,
                    size: 20,
                    color: theme.appColors.success,
                  ),
                ),
                Expanded(
                  child: Text(
                    l10n.t('recordingSavedTitle'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                SizedBox.square(
                  dimension: 32,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      Icons.close,
                      size: 17,
                      semanticLabel: l10n.t('close'),
                    ),
                    onPressed: () => ref
                        .read(savedRecordingsProvider.notifier)
                        .dismiss(widget.path),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Semantics(
              liveRegion: true,
              label: l10n.t('recordSuccess').replaceAll('{path}', widget.path),
              excludeSemantics: true,
              child: Text(
                widget.path,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) {
                final file = _action(folder: false);
                final folder = _action(folder: true);
                // 窄窗或大字号下纵向排列，保留完整操作名称。
                if (constraints.maxWidth <
                    18 * MediaQuery.textScalerOf(context).scale(14)) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [file, const SizedBox(height: 8), folder],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: file),
                    const SizedBox(width: 8),
                    Expanded(child: folder),
                  ],
                );
              },
            ),
            if (_failed) ...[
              const SizedBox(height: 8),
              Text(
                l10n.t('recordingOpenFailed'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _action({required bool folder}) {
    final colors = Theme.of(context).colorScheme;
    return TextButton.icon(
      style: TextButton.styleFrom(
        backgroundColor: colors.surfaceContainerLow,
        foregroundColor: colors.onSurface,
        shape: const RoundedRectangleBorder(
          borderRadius: AppThemeSizes.radiusMedium,
        ),
      ),
      onPressed: _opening ? null : () => _open(folder: folder),
      icon: Icon(
        folder ? Icons.folder_open_outlined : Icons.play_arrow_outlined,
        size: 18,
      ),
      label: Text(
        context.l10n.t(folder ? 'recordingOpenFolder' : 'recordingOpenFile'),
      ),
    );
  }
}
