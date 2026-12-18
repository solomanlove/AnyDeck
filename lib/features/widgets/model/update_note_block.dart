import 'dart:convert';

/// 更新弹框只识别发布模板用到的 Markdown 块，不执行命令或加载外部资源。
enum UpdateNoteKind { heading, paragraph, bullet, code }

/// 一段可展示的发布说明，保留代码块的换行和缩进。
class UpdateNoteBlock {
  const UpdateNoteBlock(this.kind, this.text, {this.level = 0});

  final UpdateNoteKind kind;
  final String text;
  final int level;

  static final _heading = RegExp(r'^(#{1,6})\s+(.+)$');
  static final _bullet = RegExp(r'^[-*]\s+');
  static final _changes = RegExp(
    r"^(?:v?(\d+\.\d+\.\d+(?:-[\w.-]+)?)\s*)?(?:更新内容|本次更新|更新说明|功能改进|what['’]s new|release notes|changelog)$",
    caseSensitive: false,
  );
  static final _guide = RegExp(
    r'安装说明|^(安装|设备工具|功能边界|校验下载|问题反馈|installation|verify downloads?|download verification|feedback)$',
    caseSensitive: false,
  );
  static final _footer = RegExp(
    r'^(已安装\s*v?\d+\..*检查更新|(?:问题反馈|feedback)\s*[:：])',
    caseSensitive: false,
  );

  /// 发布正文由两份安装文档拼接，更新列表嵌在 macOS 文档的二级标题下。
  /// 优先匹配目标版本，兼容无版本的更新标题和只有纯文本的简短说明。
  static Iterable<UpdateNoteBlock> parse(
    String notes, {
    required String version,
  }) sync* {
    final blocks = _markdown(notes).toList();
    final headings = blocks.indexed.where(
      (entry) => entry.$2.kind == UpdateNoteKind.heading,
    );
    int? exact;
    int? generic;
    var hasVersions = false;
    for (final (index, heading) in headings) {
      final match = _changes.firstMatch(heading.text);
      if (match == null) continue;
      if (match[1] == null) {
        generic ??= index;
        continue;
      }
      hasVersions = true;
      if (match[1] == version) {
        exact = index;
        break;
      }
    }
    final start = hasVersions ? exact : generic;
    if (start == null && headings.isNotEmpty) return;
    final level = start == null ? 0 : blocks[start].level;
    for (final block in blocks.skip((start ?? -1) + 1)) {
      if (block.kind == UpdateNoteKind.heading &&
          (block.level <= level ||
              _guide.hasMatch(block.text) ||
              _changes.firstMatch(block.text)?[1] != null)) {
        break;
      }
      // 发布模板将旧版升级引导放在变更列表之后、下一个标题之前。
      if (block.kind == UpdateNoteKind.paragraph &&
          _footer.hasMatch(block.text)) {
        break;
      }
      yield block;
    }
  }

  /// 先识别代码块，避免将命令中的井号误判为版本标题。
  static Iterable<UpdateNoteBlock> _markdown(String notes) sync* {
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
        code.add(line);
        continue;
      }
      if (trimmed.isEmpty) continue;
      final heading = _heading.firstMatch(trimmed);
      if (heading != null) {
        yield UpdateNoteBlock(
          UpdateNoteKind.heading,
          heading[2]!.trim(),
          level: heading[1]!.length,
        );
        continue;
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
