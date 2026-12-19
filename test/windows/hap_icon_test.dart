// HAP 图标回退只使用命令替身，验证非法路径和超限文件不会被拉回。
import 'dart:io';

import 'package:any_deck/core/adb/adb_result.dart';
import 'package:any_deck/core/apps/windows_hap_icon.dart';
import 'package:any_deck/core/harmony/hdc_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _Hdc implements HdcService {
  final commands = <String>[];
  @override
  Future<AdbResult> shell(
    String deviceId,
    String command, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    commands.add(command);
    return const AdbResult(exitCode: 0, stdout: '67108865', stderr: '');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => fail('禁止额外读取设备');
}

void main() {
  test('拒绝路径穿越、命令字符和超过 64 MiB 的 HAP', () async {
    final hdc = _Hdc();
    for (final path in [
      '../test.hap',
      '/data/../x.hap',
      '/data/x;command.hap',
      '/data/app/test.hap',
    ]) {
      expect(
        await readWindowsHapIcon(hdc, 'device', path, File('unused')),
        isNull,
      );
    }
    expect(hdc.commands, ["stat -c %s '/data/app/test.hap'"]);
  });
}
