import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:any_deck/core/adb/adb_result.dart';
import 'package:any_deck/core/apps/app_data_backup_service.dart';
import 'package:any_deck/core/apps/app_data_progress.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_adb_service.dart';
import 'support/controlled_process.dart';

const _package = 'com.example.app';
const _device = 'fixture';
const _ok = AdbResult(exitCode: 0, stdout: '', stderr: '');
const _denied = AdbResult(exitCode: 1, stdout: '', stderr: 'denied');

/// 对接真实文件流，但可独立控制 adb 退出时机和管道错误。
class _TarProcess extends ControlledProcess {
  _TarProcess() {
    _input.stream.listen(received.addAll);
  }

  final received = <int>[];
  final _input = StreamController<List<int>>();

  @override
  late IOSink stdin = IOSink(_input.sink);
}

/// 模拟 adb 提前关闭管道且返回零退出码。
class _BrokenSink extends Fake implements IOSink {
  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    throw const FileSystemException('broken pipe');
  }

  @override
  Future<void> close() async {}
}

/// 捕获各条备份路径的命令，不启动真实 ADB 或写入设备。
class _BackupAdb extends FakeAdbService {
  int sdk = 34;
  final commands = <List<String>>[];
  final process = _TarProcess();
  List<int> legacyBytes = [];
  List<int> rootBytes = [];
  AdbResult rootResult = _ok;
  AdbResult pushResult = _ok;
  AdbResult legacyResult = _ok;

  @override
  Future<Process> start(List<String> args) async {
    commands.add(args);
    return process;
  }

  @override
  Future<AdbResult> shellArgs(
    String deviceId,
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    commands.add(args);
    if (args.first == 'getprop') {
      return AdbResult(exitCode: 0, stdout: '$sdk', stderr: '');
    }
    if (args.first == 'su') {
      if (args.last.startsWith('stat')) {
        return const AdbResult(exitCode: 0, stdout: '10010:10010', stderr: '');
      }
      return rootResult;
    }
    if (args.first == 'rm') return _ok;
    throw StateError('Unexpected shell command: $args');
  }

  @override
  Future<AdbResult> run(
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    commands.add(args);
    switch (args[2]) {
      case 'backup':
        await File(args[4]).writeAsBytes(legacyBytes);
        return legacyResult;
      case 'restore':
        return legacyResult;
      case 'pull':
        await File(args.last).writeAsBytes(rootBytes);
        return _ok;
      case 'push':
        return pushResult;
      default:
        throw StateError('Unexpected adb command: $args');
    }
  }
}

void main() {
  late Directory directory;
  late _BackupAdb adb;
  late AppDataBackupService service;
  late List<AppDataProgress> progress;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('anydeck-data-');
    adb = _BackupAdb();
    service = AppDataBackupService(adb);
    progress = [];
  });

  tearDown(() async {
    adb.process.finish();
    if (!adb.process._input.isClosed) await adb.process._input.close();
    await directory.delete(recursive: true);
  });

  test('run-as 备份逐块累计字节，不推算总量，二进制内容不变', () async {
    final first = Completer<void>();
    final task = service.backupData(
      _device,
      _package,
      directory.path,
      displayName: '测试应用',
      versionName: '1.2',
      onProgress: (event) {
        progress.add(event);
        if (event.transferredBytes > 0 && !first.isCompleted) first.complete();
      },
    );
    adb.process.output.add([0, 255, 254]);
    await first.future;
    expect(progress.last.stage, AppDataStage.backupStream);
    expect(progress.last.transferredBytes, 3);
    adb.process.output.add([42, 10]);
    adb.process.finish();
    final result = await task;

    expect(result.isSuccess, isTrue);
    expect(result.stdout, contains('测试应用_data_v1.2.'));
    expect(result.stdout, endsWith('.tar'));
    expect(await File(result.stdout).readAsBytes(), [0, 255, 254, 42, 10]);
    expect(progress.first.stage, AppDataStage.checking);
    expect(progress.last.stage, AppDataStage.finishing);
    expect(progress.last.transferredBytes, 5);
    expect(progress.every((p) => p.fraction == null), isTrue);
    expect(adb.commands.last, [
      '-s',
      _device,
      'exec-out',
      'run-as',
      _package,
      'tar',
      '-C',
      '/data/data/$_package',
      '-cf',
      '-',
      '.',
    ]);
  });

  test('恢复按本地文件总字节报告进度，传完后仍等待进程退出', () async {
    final bytes = Uint8List(256 * 1024)..last = 255;
    final file = await File('${directory.path}/data.tar').writeAsBytes(bytes);
    final flushed = Completer<void>();
    final task = service.restoreData(
      _device,
      _package,
      file.path,
      onProgress: (event) {
        progress.add(event);
        if (event.stage == AppDataStage.finishing) flushed.complete();
      },
    );
    await flushed.future;
    final partial = progress.firstWhere((p) => (p.fraction ?? 0) > 0);
    expect(partial.totalBytes, bytes.length);
    expect(partial.fraction, partial.transferredBytes / bytes.length);
    expect(partial.fraction, lessThan(1));
    expect(progress.last.transferredBytes, bytes.length);
    expect(progress.last.fraction, isNull);
    expect(adb.process.ended.isCompleted, isFalse);
    adb.process.finish();
    expect((await task).isSuccess, isTrue);
    expect(adb.process.received, bytes);
    expect(adb.commands.last, [
      '-s',
      _device,
      'exec-in',
      'run-as',
      _package,
      'tar',
      '-C',
      '/data/data/$_package',
      '-xf',
      '-',
    ]);
  });

  test('旧版备份和按后缀恢复都提示手机确认，保持 .ab 命令和不定进度', () async {
    adb.sdk = 30;
    adb.legacyBytes = [1, 2];
    final backup = await service.backupData(
      _device,
      _package,
      directory.path,
      onProgress: progress.add,
    );
    expect(backup.isSuccess, isTrue);
    expect(backup.stdout, endsWith('.ab'));
    expect(adb.commands.last, [
      '-s',
      _device,
      'backup',
      '-f',
      backup.stdout,
      '-noapk',
      _package,
    ]);
    adb.sdk = 34;
    final restore = await service.restoreData(
      _device,
      _package,
      backup.stdout,
      onProgress: progress.add,
    );
    expect(restore.isSuccess, isTrue);
    expect(adb.commands.last, ['-s', _device, 'restore', backup.stdout]);
    expect(progress.map((p) => p.stage), [
      AppDataStage.checking,
      AppDataStage.legacy,
      AppDataStage.checking,
      AppDataStage.legacy,
    ]);
    expect(progress.every((p) => p.fraction == null), isTrue);
  });

  test('旧版命令失败且 run-as 被拒后，Root 重新计数并清理中转文件', () async {
    adb.sdk = 29;
    adb.legacyBytes = [9];
    adb.legacyResult = _denied;
    adb.process.output.add([3, 4]);
    adb.process.finish(1);
    adb.rootBytes = [5, 6, 7];
    final result = await service.backupData(
      _device,
      _package,
      directory.path,
      onProgress: progress.add,
    );
    expect(result.isSuccess, isTrue);
    expect(await File(result.stdout).readAsBytes(), adb.rootBytes);
    expect(
      progress.map((p) => p.stage),
      containsAllInOrder([
        AppDataStage.legacy,
        AppDataStage.backupStream,
        AppDataStage.rootArchive,
        AppDataStage.rootDownload,
        AppDataStage.finishing,
      ]),
    );
    expect(progress.last.transferredBytes, 0);
    final pull = adb.commands.firstWhere((a) => a.contains('pull'));
    expect(adb.commands.last, ['rm', '-f', pull[3]]);
  });

  test('旧版和两次 tar 命令均返回零但文件为空时，不能提示成功', () async {
    adb.sdk = 30;
    adb.process.finish();
    final result = await service.backupData(
      _device,
      _package,
      directory.path,
      onProgress: progress.add,
    );
    expect(result.isSuccess, isFalse);
    expect(adb.commands.any((a) => a.contains('pull')), isTrue);
  });

  test('写入异常不被零退出码掩盖，切换到 Root 上传、解包和清理', () async {
    final file = await File('${directory.path}/data.tar').writeAsBytes([1, 2]);
    adb.process.stdin = _BrokenSink();
    adb.process.finish();
    adb.rootResult = _denied;
    final result = await service.restoreData(
      _device,
      _package,
      file.path,
      onProgress: progress.add,
    );
    expect(result.isSuccess, isFalse);
    expect(result.message, contains('broken pipe'));
    expect(progress.map((p) => p.stage), [
      AppDataStage.checking,
      AppDataStage.restoreStream,
      AppDataStage.rootUpload,
      AppDataStage.rootExtract,
      AppDataStage.finishing,
    ]);
    expect(progress.last.totalBytes, isNull);
    final push = adb.commands.firstWhere((a) => a.contains('push'));
    expect(push[3], file.path);
    expect(adb.commands.last, ['rm', '-f', push.last]);
  });

  test('Root 上传失败时跳过解包，仍尝试清理本次临时文件', () async {
    final file = await File('${directory.path}/data.tar').writeAsBytes([1, 2]);
    adb.process.finish(1);
    adb.pushResult = _denied;
    final result = await service.restoreData(
      _device,
      _package,
      file.path,
      onProgress: progress.add,
    );
    expect(result.isSuccess, isFalse);
    expect(
      progress.map((p) => p.stage),
      isNot(contains(AppDataStage.rootExtract)),
    );
    final push = adb.commands.firstWhere((a) => a.contains('push'));
    expect(adb.commands.last, ['rm', '-f', push.last]);
  });

  test('非法包名或找不到文件时不发命令、不上报传输量', () async {
    final backup = await service.backupData(
      _device,
      'invalid package',
      directory.path,
      onProgress: progress.add,
    );
    final restore = await service.restoreData(
      _device,
      _package,
      '${directory.path}/missing.tar',
      onProgress: progress.add,
    );
    expect(backup.isSuccess, isFalse);
    expect(restore.isSuccess, isFalse);
    expect(progress, isEmpty);
    expect(adb.commands, isEmpty);
  });
}
