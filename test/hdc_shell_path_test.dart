import 'dart:io';

import 'package:any_deck/core/process/tool_path_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

/// 模拟仅在交互登录 Shell 可见的 SDK，覆盖启动输出和含空格路径。
void main() {
  test('HDC 查询校验登录参数、绝对路径和执行权限', () async {
    final dir = await Directory.systemTemp.createTemp('hdc sdk ');
    addTearDown(() => dir.deleteSync(recursive: true));
    final tool = File('${dir.path}/hdc')..createSync();
    final shell = File('${dir.path}/shell')
      ..writeAsStringSync('''#!/bin/sh
[ "\$1" = "-ilc" ] && [ "\$2" = "command -v hdc" ] || exit 1
echo welcome
echo "${tool.path}"
''');
    await Process.run('chmod', ['+x', shell.path]);
    expect(await findHdcInShell(shell.path), isNull);
    await Process.run('chmod', ['+x', tool.path]);
    expect(await findHdcInShell(shell.path), tool.path);
  }, skip: !Platform.isMacOS);
}
