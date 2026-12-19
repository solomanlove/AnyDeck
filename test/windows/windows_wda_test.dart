// WDA 全链路仅使用隔离子进程和模拟 HTTP 响应。
import 'dart:io';

import 'package:any_deck/core/ios/ios_command_service.dart';
import 'package:any_deck/core/ios/ios_wda_host.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('复用 USB 转发，验证几何、点击、滑动、输入、按键、锁屏与页面源并释放端口', () async {
    final root = await Directory.systemTemp.createTemp('AnyDeck 测试 WDA ');
    addTearDown(() => root.delete(recursive: true));
    final suffix = Platform.isWindows ? '.exe' : '';
    final path = '${root.path}/ios$suffix';
    final flutter = Platform.environment['FLUTTER_ROOT'];
    final dart = flutter == null
        ? 'dart$suffix'
        : '$flutter/bin/cache/dart-sdk/bin/dart$suffix';
    final compiled = await Process.run(dart, [
      'compile',
      'exe',
      'test/windows/wda_fixture.dart',
      '-o',
      path,
    ]);
    expect(compiled.exitCode, 0, reason: '${compiled.stderr}');
    final host = IosWdaHost(
      commands: IosCommandService(executable: path),
      forwardExecutable: path,
    );
    addTearDown(host.close);
    Future<Map<String, dynamic>> send(
      String action, [
      Map<String, dynamic> args = const {},
    ]) => host.execute('phone', action, args);
    expect((await send('start'))['ready'], isTrue);
    final port = (await send('status'))['port'] as int;
    await send('geometry');
    await send('tap', {'x': 10, 'y': 20});
    await send('swipe', {'fromX': 1, 'fromY': 20, 'toX': 50, 'toY': 100});
    await send('text', {'text': '中文'});
    await send('button', {'name': 'home'});
    await send('lock');
    expect((await send('source'))['value'], '<App/>');
    final calls = await File('${root.path}/requests').readAsString();
    for (final part in [
      '/wda/keys',
      '/wda/homescreen',
      '/wda/lock',
      '/source',
    ]) {
      expect(calls, contains(part));
    }
    await send('stop');
    expect((await send('status'))['ready'], isFalse);
    await expectLater(
      Socket.connect(
        InternetAddress.loopbackIPv4,
        port,
        timeout: const Duration(seconds: 1),
      ),
      throwsA(isA<SocketException>()),
    );
  }, timeout: const Timeout(Duration(minutes: 2)));
}
