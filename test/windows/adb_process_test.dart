// 使用临时编译的 CLI 验证 AnyDeck 生产服务与操作系统实际的 argv、管道和文件读写。
import 'dart:convert';
import 'dart:io';

import 'package:any_deck/core/adb/adb_service.dart';
import 'package:any_deck/core/adb/wireless/adb_wireless_probe.dart';
import 'package:any_deck/core/apps/app_management_service.dart';
import 'package:any_deck/core/files/file_manager_service.dart';
import 'package:any_deck/core/logcat/logcat_controller.dart';
import 'package:any_deck/core/logcat/logcat_state.dart';
import 'package:any_deck/core/process/tool_path_resolver.dart';
import 'package:any_deck/core/terminal/adb_terminal_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'adb_fixture.dart' as fake;

Future<void> _until(bool Function() done) async {
  for (var i = 0; i < 250 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  expect(done(), isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late AdbService adb;
  File local(String name) => File('${root.path}/$name');
  const id = fake.serial;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    root = await Directory.systemTemp.createTemp('AnyDeck 测试 ');
    final suffix = Platform.isWindows ? '.exe' : '';
    final binary = local('adb$suffix');
    final flutter = Platform.environment['FLUTTER_ROOT'];
    final dart = flutter == null
        ? 'dart$suffix'
        : '$flutter/bin/cache/dart-sdk/bin/dart$suffix';
    final built = await Process.run(dart, [
      'compile',
      'exe',
      'test/windows/adb_fixture.dart',
      '-o',
      binary.path,
    ]).timeout(const Duration(seconds: 90));
    expect(built.exitCode, 0, reason: '${built.stderr}\n${built.stdout}');
    replaceUserToolPaths({'adb': binary.path});
    expect(resolveToolPath('adb'), binary.path);
    adb = AdbService();
  });

  tearDownAll(() async {
    replaceUserToolPaths({});
    await root.delete(recursive: true);
  });

  test('USB 状态解析、无线序列号不匹配时撤销新连接、正确设备连接成功', () async {
    final devices = await adb.listDevices();
    expect(devices.map((d) => d.status), ['device', 'unauthorized', 'offline']);
    expect(devices.first.id, id);
    expect(devices.first.transportId, '3');
    final probe = AdbWirelessProbe(adb);
    expect(await probe.connect(fake.endpoint, 'other'), isFalse);
    expect(local('connected').existsSync(), isFalse);
    expect(await probe.connect(fake.endpoint, id), isTrue);
  });

  test('安装和卸载 APK，路径含空格、中文和特殊字符', () async {
    final apk = local('应用 & (1).apk')..writeAsStringSync('test apk');
    final apps = AppManagementService(adb);
    expect((await apps.installApk(id, apk.path)).isSuccess, isTrue);
    expect(local('installed').existsSync(), isTrue);
    expect((await apps.uninstall(id, 'org.anydeck.fixture')).isSuccess, isTrue);
    expect(local('installed').existsSync(), isFalse);
    expect(
      (await apps.installApk(id, local('不存在.apk').path)).isSuccess,
      isFalse,
    );
  });

  test('文件往返和 PNG 截图保留二进制换行与高位字节', () async {
    final files = FileManagerService(adb);
    final data = List.generate(65536, (i) => i % 256);
    final input = local('输入 1.bin')..writeAsBytesSync(data);
    final output = local('输出 2.bin');
    expect((await files.push(id, input.path, fake.remote)).isSuccess, isTrue);
    expect((await files.pull(id, fake.remote, output.path)).isSuccess, isTrue);
    expect(output.readAsBytesSync(), data);
    expect(await adb.captureScreenshot(id), base64Decode(fake.png));
  });

  test('设备端录屏只停止本次任务，等待退出后再拉取文件', () async {
    expect(await adb.isScreenRecordSupported(id), isTrue);
    final process = await adb.startScreenRecord(
      id,
      fake.recording,
      timeLimit: 12,
    );
    addTearDown(() {
      process.kill();
    });
    final streams = Future.wait([
      process.stdout.drain<void>(),
      process.stderr.drain<void>(),
    ]);
    await _until(() => local('running').existsSync());
    expect(
      (await adb.stopScreenRecord(id, remotePath: fake.recording)).isSuccess,
      isTrue,
    );
    expect(await process.exitCode.timeout(const Duration(seconds: 5)), 0);
    await streams;
    final output = local('视频 1.mp4');
    final result = await FileManagerService(adb)
        .pull(id, fake.recording, output.path);
    expect(result.isSuccess, isTrue);
    expect(output.readAsBytesSync(), [0, 1, 2, 255]);
  });

  test('Logcat 解析连续进程的 UTF-8 和 CRLF 并主动停止', () async {
    final scope = ProviderContainer();
    addTearDown(scope.dispose);
    final logs = NotifierProvider<LogcatController, LogcatState>(
      LogcatController.new,
    );
    final service = scope.read(logs.notifier);
    await service.start(id);
    await _until(() => scope.read(logs).entries.isNotEmpty);
    expect(scope.read(logs).entries.first.message, '日志就绪');
    await service.stop();
    expect(scope.read(logs).isRunning, isFalse);
  });

  test('终端真实管道交互并关闭会话和子进程', () async {
    final scope = ProviderContainer();
    addTearDown(scope.dispose);
    final sessions = NotifierProvider<AdbTerminalNotifier, AdbTerminalState>(
      AdbTerminalNotifier.new,
    );
    final service = scope.read(sessions.notifier);
    await service.createSession(id);
    final session = scope.read(sessions).getSessions(id).single;
    final process = session.process!;
    service.sendCommand(id, session.id, 'echo AnyDeck');
    await _until(
      () => scope
          .read(sessions)
          .getSessions(id)
          .single
          .lines
          .any((line) => line.text.contains('AnyDeck 终端回显')),
    );
    await service.closeSession(id, session.id);
    await process.exitCode.timeout(const Duration(seconds: 5));
    expect(scope.read(sessions).getSessions(id), isEmpty);
  });
}
