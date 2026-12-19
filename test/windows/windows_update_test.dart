// 仅使用普通测试字节和注入的启动函数，测试不运行安装程序。
import 'dart:ffi';
import 'dart:io';

import 'package:any_deck/core/update/anydeck_release.dart';
import 'package:any_deck/core/update/windows_update_installer.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const name = 'AnyDeck-Windows-x64-Setup.exe';
  const url =
      'https://github.com/solomanlove/AnyDeck/releases/download/v1.2.3/$name';
  final bytes = 'AnyDeck'.codeUnits;
  AnyDeckRelease parse({
    String location = url,
    String? digest,
    Abi abi = Abi.windowsX64,
    bool draft = false,
  }) => AnyDeckRelease.fromJson({
    'tag_name': 'v1.2.3',
    'draft': draft,
    'assets': [
      {
        'name': name,
        'browser_download_url': location,
        'size': bytes.length,
        'digest': digest ?? 'sha256:${sha256.convert(bytes)}',
      },
    ],
  }, abi);

  test('仅选择正式发布的同仓库、同版本、同架构 Setup', () {
    expect(parse().installer, Uri.parse(url));
    expect(parse().archive?.uri, Uri.parse(url));
    expect(parse(abi: Abi.macosArm64).archive, isNull);
    expect(parse(abi: Abi.windowsArm64).archive, isNull);
    expect(parse(location: url.replaceFirst('1.2.3', '1.2.2')).archive, isNull);
    expect(
      parse(location: url.replaceFirst('github', 'example')).installer,
      isNull,
    );
    expect(parse(draft: true).installer, isNull);
    expect(parse(digest: 'invalid').archive, isNull);
    expect(parse(digest: 'invalid').installer, Uri.parse(url));
  });

  test('取消降级、摘要错误及启动失败均不退出，成功交接后才退出', () async {
    final root = await Directory.systemTemp.createTemp('AnyDeck 测试 ');
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/update.exe');
    final actions = <String>[];
    Future<void> run(String current, {bool fail = false}) =>
        installWindowsUpdate(
          file,
          parse(),
          current,
          () async {
            actions.add('quit');
          },
          launch: (input) async {
            expect(input.path, file.path);
            if (fail) throw const ProcessException('fixture', []);
            actions.add('launch');
          },
        );
    await file.writeAsBytes(bytes.reversed.toList());
    await expectLater(run('1.2.2'), throwsFormatException);
    await file.writeAsBytes(bytes);
    await expectLater(run('1.2.4'), throwsFormatException);
    await expectLater(
      run('1.2.2', fail: true),
      throwsA(isA<ProcessException>()),
    );
    expect(actions, isEmpty);
    await run('1.2.2');
    expect(actions, ['launch', 'quit']);
  });
}
