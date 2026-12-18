import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/theme/app_theme.dart';
import '../../core/update/anydeck_release.dart';
import 'model/update_note_block.dart';

/// 更新弹框中可独立滚动、跨段复制的发布说明。
///
/// 传入目标版本 [release]，在有界的 Flexible 中展示该版本的更新内容。
/// 仅展示文本，不打开链接或执行代码。
class UpdateReleaseNotes extends StatelessWidget {
  const UpdateReleaseNotes({super.key, required this.release});
  final AnyDeckRelease release;

  static final _inlineCode = RegExp(r'`([^`]+)`');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final blocks = UpdateNoteBlock.parse(
      release.notes,
      version: release.version.toString(),
    ).toList();
    if (blocks.isEmpty) return const SizedBox.shrink();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.appColors.sunkenSurface,
        border: Border.symmetric(
          horizontal: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
        child: SelectionArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                context.l10n.t('updateReleaseNotes'),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              for (final (index, block) in blocks.indexed)
                Padding(
                  padding: EdgeInsets.only(
                    top: index > 0 && block.kind == UpdateNoteKind.heading
                        ? 20
                        : 8,
                  ),
                  child: _block(theme, block),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _block(ThemeData theme, UpdateNoteBlock block) {
    final scheme = theme.colorScheme;
    final body = theme.textTheme.bodyMedium?.copyWith(
      height: 1.55,
      color: scheme.onSurfaceVariant,
    );
    switch (block.kind) {
      case UpdateNoteKind.heading:
        return Text(
          block.text,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        );
      case UpdateNoteKind.code:
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: theme.appColors.panelSurface,
            border: Border.all(color: scheme.outlineVariant),
            borderRadius: AppThemeSizes.radiusMedium,
          ),
          child: Text(
            block.text,
            style: body?.copyWith(fontFamily: 'monospace', fontSize: 13),
          ),
        );
      case UpdateNoteKind.bullet:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('•  ', style: body?.copyWith(color: scheme.primary)),
            Expanded(child: _paragraph(block.text, body, scheme)),
          ],
        );
      case UpdateNoteKind.paragraph:
        return _paragraph(block.text, body, scheme);
    }
  }

  // 行内文件名和命令保留原文，去掉 Markdown 反引号。
  Widget _paragraph(String text, TextStyle? body, ColorScheme scheme) {
    if (!text.contains('`')) return Text(text, style: body);
    final spans = <TextSpan>[];
    var offset = 0;
    for (final match in _inlineCode.allMatches(text)) {
      spans.add(TextSpan(text: text.substring(offset, match.start)));
      spans.add(
        TextSpan(
          text: match[1],
          style: TextStyle(
            color: scheme.onSurface,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
      offset = match.end;
    }
    spans.add(TextSpan(text: text.substring(offset)));
    return Text.rich(TextSpan(children: spans), style: body);
  }
}
