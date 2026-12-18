import 'dart:convert';

/// 更新弹框只识别发布模板用到的 Markdown 块，不执行命令或加载外部资源。
enum UpdateNoteKind { heading, paragraph, bullet, code }

/// 一段可展示的发布说明，保留代码块的换行和缩进。
class UpdateNoteBlock {
  const UpdateNoteBlock(this.kind, this.text);

  final UpdateNoteKind kind;
  final String text;

  static final _heading = RegExp(r'^(#{1,6})\s+(.+)$');
  static final _bullet = RegExp(r'^[-*]\s+');
  static final _verification = RegExp(
    r'^(校验下载|verify downloads?|download verification)$',
    caseSensitive: false,
  );
  static final _feedback = RegExp(
    r'^(问题反馈|feedback)\s*[:：]',
    caseSensitive: false,
  );

  /// 仅过滤手动校验章节。发布模板末尾的反馈链接没有独立标题，需单独保留。
  static Iterable<UpdateNoteBlock> parse(String notes) sync* {
    int? hiddenLevel;
    var inCode = false;
    final code = <String>[];
    for (final line in LineSplitter.split(notes)) {
      final trimmed = line.trim();
      if (trimmed.startsWith('```')) {
        if (inCode && code.isNotEmpty) {
          yield UpdateNoteBlock(UpdateNoteKind.code, code.join('\n'));
          code.clear();
        }
        inCode = !inCode;
        continue;
      }
      if (inCode) {
        if (hiddenLevel == null) code.add(line);
        continue;
      }
      if (trimmed.isEmpty) continue;
      final heading = _heading.firstMatch(trimmed);
      if (heading != null) {
        final level = heading[1]!.length;
        if (hiddenLevel != null && level > hiddenLevel) continue;
        final title = heading[2]!.trim();
        hiddenLevel = _verification.hasMatch(title) ? level : null;
        if (hiddenLevel == null) {
          yield UpdateNoteBlock(UpdateNoteKind.heading, title);
        }
        continue;
      }
      if (hiddenLevel != null) {
        if (!_feedback.hasMatch(trimmed)) continue;
        hiddenLevel = null;
      }
      if (_bullet.hasMatch(trimmed)) {
        yield UpdateNoteBlock(
          UpdateNoteKind.bullet,
          trimmed.replaceFirst(_bullet, ''),
        );
      } else {
        yield UpdateNoteBlock(UpdateNoteKind.paragraph, trimmed);
      }
    }
    if (code.isNotEmpty) {
      yield UpdateNoteBlock(UpdateNoteKind.code, code.join('\n'));
    }
  }
}
