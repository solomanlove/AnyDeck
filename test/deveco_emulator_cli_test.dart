import 'dart:convert';
import 'dart:io';

import 'package:any_deck/core/emulator/harmony/deveco_emulator_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// 模拟独立工具包的 macOS 布局，所有测试仅操作临时目录与命令替身。
void main() {
  late Directory home;
  late File cli;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('anydeck-emulator-cli-');
    cli = File(
      '${home.path}/development/command-line-tools/emulator/'
      'Emulator.app/Contents/emulator/Emulator',
    );
    await cli.parent.create(recursive: true);
    await cli.create();
    if (!Platform.isWindows) await Process.run('chmod', ['700', cli.path]);
  });
  tearDown(() => home.delete(recursive: true));

  DevEcoEmulatorService withOutput(String output, {Map<String, String>? env}) =>
      DevEcoEmulatorService(
        environment: env ?? {'HOME': home.path},
        platform: TargetPlatform.macOS,
        runProcess: (path, args, {required timeout}) async {
          expect(path, cli.path);
          expect(args, ['-list', '-details']);
          return ProcessResult(0, 0, output, '');
        },
      );

  group('独立工具链', () {
    test('未配置 PATH 时从用户目录读取真实格式的实例详情', () async {
      final inventory = await withOutput(
        jsonEncode([
          {
            'uuid': 'id1',
            'name': 'Test Phone',
            'os.osVersion': 'HarmonyOS 7.0.0(26.0.0)',
            'deviceType': 'phone',
            'instancePath': '/instances/Test Phone',
            'configPath': '/studio/settings',
            'isRunning': 'false',
          },
        ]),
      ).fetchEmulators();
      expect(inventory.cliPath, cli.path);
      final item = inventory.items.single;
      expect(item.name, 'Test Phone');
      expect(item.id, 'id1');
      expect(item.apiVersion, 'HarmonyOS 7.0.0(26.0.0)');
      expect(item.deviceType, 'phone');
      expect(item.configPath, '/instances/Test Phone');
      expect(item.state, 'Stopped');
    });

    test('PATH 中的工具包 bin 目录可用于自定义安装位置', () async {
      final inventory = await withOutput(
        '[Empty]',
        env: {'PATH': '${home.path}/development/command-line-tools/bin'},
      ).fetchEmulators();
      expect(inventory.cliPath, cli.path);
      expect(inventory.items, isEmpty);
    });

    test('保留 CLI 查询错误，避免将损坏输出当作空列表', () async {
      await expectLater(
        withOutput('bad output').fetchEmulators(),
        throwsFormatException,
      );
    });

    test('缺少鸿蒙 CLI 时忽略同名 Android 工具并回退扫描目录', () async {
      await cli.delete();
      final android = File('${home.path}/android/sdk/emulator/emulator');
      await android.parent.create(recursive: true);
      await android.create();
      await Directory('${home.path}/.Huawei/DevEcoStudio/emulator/Legacy')
          .create(recursive: true);
      final inventory = await withOutput(
        '',
        env: {'HOME': home.path, 'PATH': android.parent.path},
      ).fetchEmulators();
      expect(inventory.cliPath, isNull);
      expect(inventory.items.single.name, 'Legacy');
    });
  }, skip: Platform.isWindows);

  for (final running in [true, false]) {
    test('按实例名提交${running ? "启动" : "停止"}并回读状态', () async {
      const name = 'Test Phone';
      final commands = <List<String>>[];
      final service = DevEcoEmulatorService(
        startDetached: (path, args) async {
          expect(path, cli.path);
          commands.add(args);
        },
        runProcess: (path, args, {required timeout}) async {
          expect(path, cli.path);
          commands.add(args);
          final output = args.first == '-list'
              ? jsonEncode([
                  {'name': name, 'isRunning': running},
                ])
              : '';
          return ProcessResult(0, 0, output, '');
        },
      );
      expect(
        await service.setRunning(cli.path, name, running: running),
        isTrue,
      );
      expect(commands, [
        [running ? '-start' : '-stop', name],
        ['-list', '-details'],
      ]);
    });
  }

  test('停止不存在的实例即使 CLI 返回 0 也不会报告成功', () async {
    final service = DevEcoEmulatorService(
      runProcess: (path, args, {required timeout}) async =>
          ProcessResult(0, 0, args.first == '-list' ? '[Empty]' : '', ''),
    );
    expect(await service.setRunning(cli.path, 'Gone', running: false), isFalse);
  });
}
