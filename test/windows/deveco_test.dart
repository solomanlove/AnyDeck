// Windows DevEco 只执行模拟命令，覆盖含空格的应用和实例名称。
import 'dart:io';

import 'package:any_deck/core/emulator/harmony/deveco_emulator_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Windows DevEco 识别 IDE 与 CLI，排除 Android 同名程序并核对启停状态', () async {
    final temp = await Directory.systemTemp.createTemp('AnyDeck DevEco ');
    addTearDown(() => temp.delete(recursive: true));
    final root = '${temp.path}/DevEco Studio';
    final studio = '$root/bin/devecostudio64.exe';
    final cli = '$root/tools/emulator/Emulator.exe';
    final android = '${temp.path}/Android/Sdk/emulator';
    await File('$android/Emulator.exe').create(recursive: true);
    await File(studio).create(recursive: true);
    final calls = <List<String>>[];
    var running = false;
    const name = '测试 Phone';
    final service = DevEcoEmulatorService(
      platform: TargetPlatform.windows,
      environment: {'PATH': android, 'DEVECO_STUDIO_HOME': root},
      runProcess: (exe, args, {required timeout}) async {
        expect(exe, cli);
        if (args.first == '-stop') {
          expect(args, ['-stop', name]);
          running = false;
        } else {
          expect(args, ['-list', '-details']);
        }
        return ProcessResult(
          1,
          0,
          '[{"name":"$name","isRunning":$running}]',
          '',
        );
      },
      startDetached: (exe, args) async {
        calls.add([exe, ...args]);
        if (exe == cli) running = true;
      },
    );
    expect((await service.fetchEmulators()).cliPath, isNull);
    await File(cli).create(recursive: true);
    expect((await service.fetchEmulators()).cliPath, cli);
    expect(await service.findDevEcoStudio(), studio);
    expect(await service.openDevEcoStudio(), isTrue);
    expect(await service.setRunning(cli, name, running: true), isTrue);
    expect(await service.setRunning(cli, name, running: false), isTrue);
    expect(calls, [
      [studio],
      [cli, '-start', name],
    ]);
  });
}
