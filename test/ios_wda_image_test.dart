import 'dart:io';

import 'package:any_deck/core/adb/adb_result.dart';
import 'package:any_deck/core/ios/ios_command_service.dart';
import 'package:any_deck/core/ios/ios_wda_image.dart';
import 'package:flutter_test/flutter_test.dart';

/// 模拟 go-ios 在 stderr 报告挂载状态，避免单元测试访问网络或设备。
class _Commands extends IosCommandService {
  String version = '15.8.8';
  bool mounted = false;
  bool reject = false;
  final calls = <String>[];

  @override
  Future<AdbResult> run(
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    expect(args.last, '--udid=phone');
    calls.add(args.first == 'info' ? 'info' : args[1]);
    if (args.contains('mount')) {
      expect(args, contains('--path=/mock image.dmg'));
      mounted = !reject;
    }
    return AdbResult(
      exitCode: 0,
      stdout: args.first == 'info' ? '{"ProductVersion":"$version"}' : '',
      stderr: mounted
          ? '{"msg":"image signature","signature":"abcd"}'
          : '{"msg":"none"}',
    );
  }
}

void main() {
  late _Commands commands;
  late IosWdaImage image;
  setUp(() {
    commands = _Commands();
    image = IosWdaImage(
      commands,
      resolve: (_) async => File('/mock image.dmg'),
    );
  });
  test('15.8.8 直接挂载兼容镜像并回读签名，再次启动复用', () async {
    await image.prepare('phone', () {});
    await image.prepare('phone', () {});
    expect(commands.calls, ['info', 'list', 'mount', 'list', 'info', 'list']);
  });
  test('命令成功但手机拒绝镜像时终止启动', () async {
    commands.reject = true;
    await expectLater(
      image.prepare('phone', () {}),
      throwsA(predicate((e) => '$e'.contains('iosWdaImageFailed'))),
    );
  });
  test('其他版本使用 go-ios 自动挂载', () async {
    commands.version = '15.7.9';
    await image.prepare('phone', () {});
    expect(commands.calls, ['info', 'auto']);
  });
}
