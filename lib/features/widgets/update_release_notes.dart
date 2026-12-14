import 'package:material_ui/material_ui.dart';

/// 展示官方 Release 正文，保留标题、列表与代码块的层次，并支持选中复制。
/// [notes] 来自发布元数据，仅作为文本展示。
class UpdateReleaseNotes extends StatelessWidget {
  const UpdateReleaseNotes({super.key, required this.notes});
  final String notes;

  static final _heading = RegExp(r'^#{1,6}\s+');
  static final _bullet = RegExp(r'^[-*]\s+');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final spans = <TextSpan>[];
    var inCode = false;
    for (final line in notes.split('\n')) {
      if (line.trimLeft().startsWith('```')) {
        inCode = !inCode;
        continue;
      }
      final heading = !inCode && _heading.hasMatch(line);
      final text = inCode
          ? line
          : heading
          ? line.replaceFirst(_heading, '')
          : line.replaceFirst(_bullet, '• ');
      spans.add(
        TextSpan(
          text: spans.isEmpty ? text : '\n$text',
          style: inCode
              ? const TextStyle(fontFamily: 'monospace')
              : heading
              ? theme.titleSmall
              : null,
        ),
      );
    }
    return SelectableText.rich(
      TextSpan(style: theme.bodyMedium, children: spans),
    );
  }
}
