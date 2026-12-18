// 私有制品仅以临时测试文件验证哈希，不启动任何服务。
import 'dart:io';

import 'package:any_deck/core/nearby_share/share_host_path.dart';
import 'package:any_deck/core/nearby_share/windows_share_core.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Windows 互传接收路径只允许本地绝对路径', () {
    expect(ShareHostPath.windowsAbsolute(r'C:\用户\桌面\照片 1.jpg'), isTrue);
    expect(ShareHostPath.windowsAbsolute('D:/AnyDeck/'), isTrue);
    for (final path in [
      r'C:foo',
      r'..\a',
      r'\\server\path',
      r'\\?\C:\test',
      r'C:\folder\..\other',
      r'C:/tmp\../test',
      r'Q:\aux.txt',
      r'R:\file.txt:stream',
      r'C:\a.\b',
      'D:/a\u0000b',
    ]) {
      expect(ShareHostPath.windowsAbsolute(path), isFalse, reason: path);
    }
  });

  test('未锁定、被篡改、缺失的 Share Core 一律不启动', () async {
    final dir = await Directory.systemTemp.createTemp('AnyDeck share ');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/fixture.bin');
    final hash = sha256.convert([1, 2, 3]).toString();
    expect(await WindowsShareCore.check(file, expected: hash), isFalse);
    await file.writeAsBytes([1, 2, 3]);
    expect(await WindowsShareCore.check(file, expected: ''), isFalse);
    expect(await WindowsShareCore.check(file, expected: hash), isTrue);
    await file.writeAsBytes([1, 2, 4]);
    expect(await WindowsShareCore.check(file, expected: hash), isFalse);
  });
}
