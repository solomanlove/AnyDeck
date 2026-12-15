import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:any_deck/core/adb/adb_result.dart';
import 'package:any_deck/core/ios/ios_command_service.dart';
import 'package:any_deck/core/ios/ios_screenshot_capture.dart';
import 'package:any_deck/core/ios/ios_screenshot_fallback.dart';
import 'package:any_deck/core/ios/ios_screenshot_tunnel.dart';
import 'package:flutter_test/flutter_test.dart';

const _success = AdbResult(exitCode: 0, stdout: '', stderr: '');
const _missingImage = AdbResult(
  exitCode: 1,
  stdout: '{"level":"WARN","msg":"go-ios agent is not running"}',
  stderr:
      '{"level":"ERROR","msg":"Starting screenshot service failed",'
      '"err":"the Developer Disk Image must be mounted — run ios image auto"}',
);

/// 命令桩写入指定输出，验证恢复顺序、文件生命周期及设备参数。
class _ScreenshotRunner {
  final calls = <List<String>>[];
  final timeouts = <Duration>[];
  final results = <AdbResult>[];
  bool writeFile = true;
  String? outputPath;
  Completer<void>? gate;

  Future<AdbResult> run(
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    calls.add(args);
    timeouts.add(timeout);
    await gate?.future;
    final result = results.isEmpty ? _success : results.removeAt(0);
    if (args.first == 'screenshot') {
      outputPath = args
          .singleWhere((arg) => arg.startsWith('--output='))
          .substring('--output='.length);
      if (writeFile && result.isSuccess) {
        await File(outputPath!).writeAsBytes([137, 80, 78, 71]);
      }
    }
    return result;
  }
}

// 真机返回的同一条错误同时包含镜像建议，必须优先处理 Tunnel。
const _missingTunnel = AdbResult(
  exitCode: 1,
  stdout: '{"level":"WARN","msg":"go-ios agent is not running"}',
  stderr: '{"level":"ERROR","err":"iOS 27 needs an active tunnel '
      '(InvalidService DVTSecureSocketProxy. Have you mounted the Developer Image?)"}',
);
const _ready = AdbResult(
  exitCode: 0,
  stdout: '[{"udid":"device-a","rsdPort":1234}]',
  stderr: '',
);

void main() {
  test('已有目标 Tunnel 时重试一次，不误挂载镜像', () async {
    final runner = _ScreenshotRunner()..results.addAll([_missingTunnel, _ready]);
    final capture = IosScreenshotCapture(
      runner.run,
      tunnel: IosScreenshotTunnel(runner.run, () => throw StateError('重复启动')),
    );
    expect(await capture.capture('device-a'), isNotEmpty);
    expect(runner.calls[1], ['tunnel', 'ls', '--udid=device-a']);
    expect(runner.calls.map((args) => args.first), [
      'screenshot', 'tunnel', 'screenshot',
    ]);
  });

  test('自动预览不启动 Tunnel，重试仍缺 Tunnel 时停止恢复', () async {
    final runner = _ScreenshotRunner()
      ..results.addAll([_missingTunnel, _missingTunnel, _ready, _missingTunnel]);
    final capture = IosScreenshotCapture(
      runner.run,
      tunnel: IosScreenshotTunnel(runner.run, () => throw StateError('重复启动')),
    );
    await expectLater(
      capture.capture('device-a', allowDeveloperImageMount: false),
      throwsA(isA<IosTunnelException>()),
    );
    expect(runner.calls, hasLength(1));
    await expectLater(
      capture.capture('device-a'),
      throwsA(isA<IosTunnelException>()),
    );
    expect(runner.calls, hasLength(4));
  });

  test('通道恢复后仍缺镜像时单独恢复一次', () async {
    final runner = _ScreenshotRunner()
      ..results.addAll([_missingTunnel, _ready, _missingImage, _success]);
    final capture = IosScreenshotCapture(
      runner.run,
      tunnel: IosScreenshotTunnel(runner.run, () => throw StateError('重复启动')),
    );
    expect(await capture.capture('device-a'), isNotEmpty);
    expect(runner.calls.map((args) => args.first), [
      'screenshot', 'tunnel', 'screenshot', 'image', 'screenshot',
    ]);
  });

  test('忽略日志、空列表及其他手机的 Tunnel', () {
    expect(IosScreenshotTunnel.containsDevice(
      '{"udid":"device-a"}\n[]\n[{"udid":"device-ab"}]', 'device-a',
    ), isFalse);
  });

  test('启动失败后释放互斥，下一次可复用外部通道', () async {
    final runner = _ScreenshotRunner()..results.addAll([
      _missingTunnel,
      const AdbResult(exitCode: 1, stdout: '', stderr: 'connection refused'),
      _missingTunnel,
      _ready,
    ]);
    final capture = IosScreenshotCapture(
      runner.run,
      tunnel: IosScreenshotTunnel(runner.run, () => '/missing/anydeck/ios'),
    );
    await expectLater(
      capture.capture('device-a'),
      throwsA(isA<IosTunnelException>()),
    );
    expect(await capture.capture('device-a'), isNotEmpty);
    expect(runner.calls, hasLength(5));
  });

  test('服务未运行时按需启动 userspace，等待目标设备并清理进程目录', () async {
    if (Platform.isWindows) return;
    final dir = await Directory.systemTemp.createTemp('anydeck_test_');
    addTearDown(() => dir.delete(recursive: true));
    final cli = File('${dir.path}/ios');
    await cli.writeAsString(r'''#!/bin/sh
echo "$@" > "$0.args"
echo "$PWD" > "$0.dir"
exec sleep 30
''');
    await Process.run('chmod', ['+x', cli.path]);
    final runner = _ScreenshotRunner()..results.addAll([
      _missingTunnel,
      const AdbResult(exitCode: 1, stdout: '', stderr: 'connection refused'),
      const AdbResult(exitCode: 0, stdout: '[]', stderr: ''),
      _ready,
    ]);
    final capture = IosScreenshotCapture(
      runner.run,
      tunnel: IosScreenshotTunnel(runner.run, () => cli.path),
    );
    expect(await capture.capture('device-a'), isNotEmpty);
    expect(runner.calls, hasLength(5));
    final args = await File('${cli.path}.args').readAsString();
    expect(args, contains('tunnel start --userspace --udid=device-a'));
    final path = await File('${cli.path}.dir').readAsString();
    expect(await Directory(path.trim()).exists(), isFalse);
  });

  test('Instruments 截图超时只回退一次，不误挂载镜像', () async {
    final runner = _ScreenshotRunner()..results.add(const AdbResult(
      exitCode: 1, stdout: '',
      stderr: 'TakeScreenshot: Timed out waiting for response for message:1 channel:1',
    ));
    var fallbackCalls = 0;
    final capture = IosScreenshotCapture(runner.run, fallback: (udid) async {
      expect(udid, 'device-a');
      fallbackCalls++;
      return Uint8List.fromList([1, 2, 3]);
    });
    expect(await capture.capture('device-a'), [1, 2, 3]);
    expect(fallbackCalls, 1);
    expect(runner.calls, hasLength(1));
    expect(await File(runner.outputPath!).parent.exists(), isFalse);
  });

  test('截图回退失败保留两条错误且允许后续重试', () async {
    final runner = _ScreenshotRunner()..results.add(const AdbResult(
      exitCode: 1, stdout: '',
      stderr: 'TakeScreenshot: Timed out waiting for response',
    ));
    final capture = IosScreenshotCapture(runner.run, fallback: (_) async {
      throw StateError('DeviceLocked');
    });
    await expectLater(capture.capture('device-a'), throwsA(predicate(
      (error) => '$error'.contains('TakeScreenshot') && '$error'.contains('DeviceLocked'),
    )));
    expect(await capture.capture('device-a'), isA<Uint8List>());
  });

  test('正常截图不挂载镜像，返回字节并清理临时目录', () async {
    final runner = _ScreenshotRunner();
    final bytes = await IosScreenshotCapture(runner.run).capture('device-a');
    expect(bytes, [137, 80, 78, 71]);
    expect(runner.calls, hasLength(1));
    expect(runner.calls.single, contains('--udid=device-a'));
    expect(await File(runner.outputPath!).parent.exists(), isFalse);
  });

  test('缺少镜像时定向挂载，再重试一次截图', () async {
    final runner = _ScreenshotRunner()
      ..results.addAll([_missingImage, _success, _success]);
    await IosScreenshotCapture(runner.run).capture('device-a');
    expect(runner.calls.map((args) => args.first), [
      'screenshot',
      'image',
      'screenshot',
    ]);
    expect(runner.calls[1], ['image', 'auto', '--udid=device-a']);
    expect(
      runner.calls.every((args) => args.contains('--udid=device-a')),
      isTrue,
    );
    expect(runner.timeouts[1], const Duration(minutes: 5));
    expect(await File(runner.outputPath!).parent.exists(), isFalse);
  });

  test('自动屏幕预览缺少镜像只报告错误，不下载挂载或重试', () async {
    final runner = _ScreenshotRunner()..results.add(_missingImage);
    await expectLater(
      IosScreenshotCapture(runner.run).capture(
        'device-a', allowDeveloperImageMount: false,
      ),
      throwsA(predicate((error) => '$error'.contains('Developer Disk Image'))),
    );
    expect(runner.calls.map((args) => args.first), ['screenshot']);
    expect(runner.timeouts, [const Duration(seconds: 15)]);
    expect(await File(runner.outputPath!).parent.exists(), isFalse);
  });

  test('自动预览与已有截图共享同设备请求，不额外启动 CLI', () async {
    final gate = Completer<void>();
    final runner = _ScreenshotRunner()..gate = gate;
    final capture = IosScreenshotCapture(runner.run);
    final first = capture.capture('device-a', allowDeveloperImageMount: false);
    final second = capture.capture('device-a');
    expect(identical(first, second), isTrue);
    gate.complete();
    await Future.wait([first, second]);
    expect(runner.calls, hasLength(1));
  });

  test('挂载失败保留 stderr 中的真实错误并停止重试', () async {
    final runner = _ScreenshotRunner()
      ..results.addAll([
        _missingImage,
        const AdbResult(
          exitCode: 1,
          stdout: '{"level":"WARN","msg":"agent is not running"}',
          stderr: '{"level":"ERROR","err":"DeviceLocked"}',
        ),
      ]);
    await expectLater(
      IosScreenshotCapture(runner.run).capture('device-a'),
      throwsA(
        predicate((error) => error.toString() == 'Exception: DeviceLocked'),
      ),
    );
    expect(runner.calls, hasLength(2));
    expect(await File(runner.outputPath!).parent.exists(), isFalse);
  });

  test('重试仍失败时终止，不无限挂载', () async {
    final runner = _ScreenshotRunner()
      ..results.addAll([_missingImage, _success, _missingImage]);
    await expectLater(
      IosScreenshotCapture(runner.run).capture('device-a'),
      throwsException,
    );
    expect(runner.calls, hasLength(3));
    expect(await File(runner.outputPath!).parent.exists(), isFalse);
  });

  test('普通断连和 tunnel 警告不触发镜像挂载', () async {
    final runner = _ScreenshotRunner()
      ..results.add(
        const AdbResult(
          exitCode: 1,
          stdout: '{"level":"WARN","msg":"go-ios agent is not running"}',
          stderr: 'device disconnected',
        ),
      );
    await expectLater(
      IosScreenshotCapture(runner.run).capture('device-a'),
      throwsA(
        predicate((error) => error.toString().contains('device disconnected')),
      ),
    );
    expect(runner.calls, hasLength(1));
  });

  test('命令成功但没有文件时仍失败且清理临时目录', () async {
    final runner = _ScreenshotRunner()..writeFile = false;
    await expectLater(
      IosScreenshotCapture(runner.run).capture('device-a'),
      throwsException,
    );
    expect(await File(runner.outputPath!).parent.exists(), isFalse);
  });

  test('同设备并发请求共享恢复流程，完成后允许新截图', () async {
    final gate = Completer<void>();
    final runner = _ScreenshotRunner()..gate = gate;
    final capture = IosScreenshotCapture(runner.run);
    final first = capture.capture('device-a');
    final second = capture.capture('device-a');
    expect(identical(first, second), isTrue);
    gate.complete();
    await Future.wait([first, second]);
    await capture.capture('device-a');
    expect(runner.calls, hasLength(2));
  });

  test('失败后的请求不会复用已失败的 Future', () async {
    final runner = _ScreenshotRunner()
      ..results.add(
        const AdbResult(exitCode: 1, stdout: '', stderr: 'offline'),
      );
    final capture = IosScreenshotCapture(runner.run);
    await expectLater(capture.capture('device-a'), throwsException);
    expect(await capture.capture('device-a'), isA<Uint8List>());
  });

  test('go-ios 退出码为零但 stderr 含 ERROR 时也判为失败', () async {
    if (Platform.isWindows) return;
    final service = IosCommandService(executable: '/bin/sh');
    final result = await service.run([
      '-c',
      '''printf '%s\\n' '{"level":"ERROR","err":"DeviceLocked"}' >&2''',
    ]);
    expect(result.isSuccess, isFalse);
    expect(result.stderr, contains('DeviceLocked'));
  });

  // 仅显式传入 UDID 时访问真机；常规回归不调用真实 go-ios。
  const udid = String.fromEnvironment('IOS_SCREENSHOT_UDID');
  if (udid.isNotEmpty) {
    TestWidgetsFlutterBinding.ensureInitialized();
    test('真机 screenshotr 回退及 asset 提取可解码', () async {
      final bytes = await captureIosScreenshotFallback(
        udid,
        iosExecutable: IosCommandService().executable,
        runPython: IosCommandService(executable: 'python3').run,
      );
      final codec = await ui.instantiateImageCodec(bytes);
      final image = (await codec.getNextFrame()).image;
      expect(image.width, greaterThan(0));
      expect(image.height, greaterThan(0));
      image.dispose();
      codec.dispose();
    });
    test('真机截图字节可以被 Flutter 解码', () async {
      final bytes = await IosCommandService().captureScreenshot(udid);
      final codec = await ui.instantiateImageCodec(bytes);
      final image = (await codec.getNextFrame()).image;
      expect(image.width, greaterThan(0));
      expect(image.height, greaterThan(0));
      image.dispose();
      codec.dispose();
    }, timeout: const Timeout(Duration(minutes: 6)));
  }
}
