import 'package:flutter/material.dart';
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
            maxWidth: 600,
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
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(
                  Icons.check_circle_outline,
                  size: 20,
                  color: theme.appColors.success,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      l10n.t('recordSuccess').replaceAll('{path}', widget.path),
                    ),
                  ),
                ),
                IconButton(
                  icon: Icon(
                    Icons.close,
                    size: 17,
                    semanticLabel: l10n.t('close'),
                  ),
                  onPressed: () => ref
                      .read(savedRecordingsProvider.notifier)
                      .dismiss(widget.path),
                ),
              ],
            ),
            Wrap(
              children: [
                TextButton.icon(
                  onPressed: _opening ? null : () => _open(folder: false),
                  icon: const Icon(Icons.play_arrow_outlined, size: 18),
                  label: Text(l10n.t('recordingOpenFile')),
                ),
                TextButton.icon(
                  onPressed: _opening ? null : () => _open(folder: true),
                  icon: const Icon(Icons.folder_open_outlined, size: 18),
                  label: Text(l10n.t('recordingOpenFolder')),
                ),
              ],
            ),
            if (_failed)
              Text(
                l10n.t('recordingOpenFailed'),
                style: TextStyle(color: colors.error),
              ),
          ],
        ),
      ),
    );
  }
}
