import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:any_deck/core/adb/adb_result.dart';
import 'package:any_deck/core/adb/adb_service.dart';
import 'package:any_deck/core/foldable/foldable_screen_session.dart';
import 'package:flutter_test/flutter_test.dart';

/// 模拟 adb 的 stdin/stdout 与退出时序，不启动进程或改变真机状态。
class _HelperProcess implements Process {
  _HelperProcess({bool ready = true, int version = 1}) {
    stdin = IOSink(_input.sink);
    _input.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          final command = jsonDecode(line) as Map<String, dynamic>;
          commands.add(command);
          if (command['command'] == 'state' && exitOnState) {
            finish();
            return;
          }
          emit({
            'id': command['id'],
            'ok': command['command'] != 'state' || failureCode == null,
            if (failureCode != null) 'code': failureCode,
          });
          if (command['command'] == 'close') scheduleMicrotask(finish);
        }, onDone: finish);
    if (ready) {
      scheduleMicrotask(() => emit({'ready': true, 'version': version}));
    }
  }

  final _input = StreamController<List<int>>();
  final _output = StreamController<List<int>>();
  final _errors = StreamController<List<int>>();
  final _exit = Completer<int>();
  final commands = <Map<String, dynamic>>[];
  String? failureCode;
  bool exitOnState = false;

  void emit(Map<String, dynamic> message) {
    if (!_output.isClosed) _output.add(utf8.encode('${jsonEncode(message)}\n'));
  }

  void finish() {
    if (_exit.isCompleted) return;
    _output.close();
    _errors.close();
    _exit.complete(0);
  }

  @override
  late final IOSink stdin;
  @override
  Stream<List<int>> get stdout => _output.stream;
  @override
  Stream<List<int>> get stderr => _errors.stream;
  @override
  Future<int> get exitCode => _exit.future;
  @override
  int get pid => 1;
  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    finish();
    return true;
  }
}

/// 模拟旧连接只返回 Shell 文本以及新连接的 shell_v2 能力列表。
class _HelperAdb extends AdbService {
  _HelperAdb(this.features, {this.hasHelper = true});

  final String features;
  final bool hasHelper;
  final process = _HelperProcess();
  String? pushedPath;
  late List<String> launchArgs;

  @override
  Future<AdbResult> run(
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (args[2] == 'features') {
      return AdbResult(exitCode: 0, stdout: features, stderr: '');
    }
    if (args[2] == 'push') {
      pushedPath = args.last;
      return const AdbResult(exitCode: 0, stdout: '', stderr: '');
    }
    if (args[2] == 'shell' && args[3] == 'sha256sum') {
      final path = args.last;
      final digest = path.split('-').last.split('.').first;
      return AdbResult(
        exitCode: 0,
        stdout: hasHelper ? '$digest  $path\n' : 'No such file or directory\n',
        stderr: '',
      );
    }
    throw StateError('Unexpected ADB call: $args');
  }

  @override
  Future<Process> start(List<String> args) async {
    launchArgs = args;
    return process;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final (features, commandPrefix) in [
    ('stat_v2,shell_v2\n', ['shell', '-T', 'env']),
    (
      '',
      [
        'shell',
        '-tt',
        'stty',
        '-echo',
        '&&',
        'trap',
        "''",
        'HUP',
        '&&',
        'exec',
        'env',
      ],
    ),
  ]) {
    test('设备 Helper 按 ADB 能力使用 ${commandPrefix[1]} 传输', () async {
      final adb = _HelperAdb(features);
      final session = await AdbFoldableScreenSession.start(adb, 'test-device');
      addTearDown(session.close);

      expect(adb.launchArgs.skip(2).take(commandPrefix.length), commandPrefix);
    });
  }

  test('旧 Shell 返回成功但缺少 JAR 摘要时先上传 Helper', () async {
    final adb = _HelperAdb('', hasHelper: false);
    final session = await AdbFoldableScreenSession.start(adb, 'test-device');
    addTearDown(session.close);

    expect(adb.pushedPath, isNotNull);
    expect(adb.launchArgs, contains('CLASSPATH=${adb.pushedPath}'));
  });

  test('握手不切屏，请求、取消与关闭按 JSON 协议执行', () async {
    final process = _HelperProcess();
    final session = await AdbFoldableScreenSession.connect(process);
    expect(process.commands, isEmpty);
    expect(session.ownsOverride, isFalse);
    await session.requestState(7);
    expect(session.ownsOverride, isTrue);
    expect(process.commands.single['state'], 7);
    await session.reset();
    expect(session.ownsOverride, isFalse);
    await session.close();
    await session.close();
    expect(process.commands.map((value) => value['command']), [
      'state',
      'reset',
      'close',
    ]);
  });

  test('仅匹配当前目标的取消事件释放本地所有权', () async {
    final process = _HelperProcess();
    final session = await AdbFoldableScreenSession.connect(process);
    await session.requestState(9);
    process.emit({'event': 'canceled', 'state': 7});
    await Future<void>.delayed(Duration.zero);
    expect(session.ownsOverride, isTrue);
    process.emit({'event': 'canceled', 'state': 9});
    await Future<void>.delayed(Duration.zero);
    expect(session.ownsOverride, isFalse);
    await session.close();
  });

  for (final code in ['busy', 'external_override']) {
    test('设备占用 $code 映射独立提示，不能认领请求', () async {
      final process = _HelperProcess()..failureCode = code;
      final session = await AdbFoldableScreenSession.connect(process);
      await expectLater(
        session.requestState(0),
        throwsA(FoldableScreenError.busyExternal),
      );
      expect(session.ownsOverride, isFalse);
      await session.close();
    });
  }

  test('请求中设备进程退出，立即结束等待并释放所有权', () async {
    final process = _HelperProcess()..exitOnState = true;
    final session = await AdbFoldableScreenSession.connect(process);
    await expectLater(
      session.requestState(0),
      throwsA(FoldableScreenError.unavailable),
    );
    expect(session.ownsOverride, isFalse);
    await session.close();
  });

  test('设备明确不支持请求时区分临时断线', () async {
    final process = _HelperProcess()..failureCode = 'unsupported';
    final session = await AdbFoldableScreenSession.connect(process);
    await expectLater(
      session.requestState(0),
      throwsA(FoldableScreenError.unsupported),
    );
    expect(session.ownsOverride, isFalse);
    await session.close();
  });

  test('握手超时关闭 stdin 和进程，不发送状态请求', () async {
    final process = _HelperProcess(ready: false);
    await expectLater(
      AdbFoldableScreenSession.connect(
        process,
        timeout: const Duration(milliseconds: 5),
      ),
      throwsA(isA<TimeoutException>()),
    );
    expect(await process.exitCode, 0);
    expect(process.commands, isEmpty);
  });

  test('协议版本不匹配时停止会话', () async {
    final process = _HelperProcess(version: 2);
    await expectLater(
      AdbFoldableScreenSession.connect(process),
      throwsA(FoldableScreenError.failed),
    );
    expect(
      process.commands.where((command) => command['command'] == 'state'),
      isEmpty,
    );
  });
}
