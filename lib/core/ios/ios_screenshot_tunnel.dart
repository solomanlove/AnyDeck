import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../adb/adb_result.dart';

/// 保留命令诊断供日志和 MCP 使用，截图页按此前缀显示本地化操作提示。
class IosTunnelException implements Exception {
  const IosTunnelException(this.detail);

  static const prefix = 'iOS Tunnel: ';
  final String detail;

  @override
  String toString() => '$prefix$detail';
}

/// 截图期间共享免提权的 go-ios 进程。外部服务只查询，不停止或接管。
class IosScreenshotTunnel {
  IosScreenshotTunnel(this._run, this._executable);

  final Future<AdbResult> Function(List<String>, {required Duration timeout})
  _run;
  final String Function() _executable;
  Process? _process;
  Directory? _directory;
  Future<void>? _starting;
  Future<void>? _stopping;
  int _users = 0;
  bool _disposed = false;
  String? _failure;

  /// 最后一项截图完成后释放进程，包括 MCP 临时服务和失败路径。
  Future<T> withTunnel<T>(String udid, Future<T> Function() capture) async {
    _users++;
    try {
      await _stopping;
      await _ensureReady(udid);
      return await capture();
    } finally {
      if (--_users == 0) await _stop();
    }
  }

  Future<void> _ensureReady(String udid) async {
    final watch = Stopwatch()..start();
    while (!_disposed && watch.elapsed < const Duration(seconds: 12)) {
      final result = await _run([
        'tunnel',
        'ls',
        '--udid=$udid',
      ], timeout: const Duration(seconds: 2));
      if (_disposed) break;
      if (result.isSuccess) {
        // 返回空数组只代表服务已启动，其他手机的通道也不能用于此次截图。
        if (containsDevice(result.stdout, udid)) return;
      } else {
        final detail = '${result.stderr}\n${result.stdout}'.trim();
        if (!RegExp(
          'connection refused|actively refused|agent is not running',
          caseSensitive: false,
        ).hasMatch(detail)) {
          throw IosTunnelException(detail);
        }
        try {
          await (_starting ??= _start(udid));
        } on IOException catch (error) {
          throw IosTunnelException(error.toString());
        }
      }
      if (_failure != null) throw IosTunnelException(_failure!);
      await Future<void>.delayed(const Duration(milliseconds: 700));
    }
    throw IosTunnelException(
      _disposed ? 'disposed' : 'Device tunnel timed out',
    );
  }

  /// 忽略混入 stdout 的日志行，只接受列表内完全匹配的设备标识。
  static bool containsDevice(String output, String udid) {
    for (final line in const LineSplitter().convert(output)) {
      if (!line.trimLeft().startsWith('[')) continue;
      try {
        final entries = jsonDecode(line) as List;
        for (final entry in entries.whereType<Map>()) {
          if ((entry['udid'] ?? entry['Udid'] ?? entry['UDID']) == udid) {
            return true;
          }
        }
      } on FormatException {
        continue;
      }
    }
    return false;
  }

  Future<void> _start(String udid) async {
    final directory = await Directory.systemTemp.createTemp('anydeck_tunnel_');
    _directory = directory;
    if (_disposed) return;
    final process = await Process.start(_executable(), [
      'tunnel',
      'start',
      '--userspace',
      '--udid=$udid',
      '--pair-record-path=${directory.path}',
    ], workingDirectory: directory.path);
    _process = process;
    // 持续排空两条管道，不缓存配对信息。
    unawaited(process.stdout.drain<void>());
    unawaited(process.stderr.drain<void>());
    unawaited(
      process.exitCode.then((code) {
        if (_process == process) _failure = 'ios tunnel start exited ($code)';
      }),
    );
  }

  /// Provider 提前销毁时也只回收自己创建的进程。
  void dispose() {
    _disposed = true;
    unawaited(_stop());
  }

  Future<void> _stop() => _stopping ??= _release().whenComplete(() {
    _stopping = null;
  });

  Future<void> _release() async {
    try {
      await _starting;
    } on IOException {
      // 启动错误已由等待就绪的调用方上报。
    }
    final process = _process;
    _process = null;
    if (process != null) {
      process.kill();
      await process.exitCode.timeout(
        const Duration(seconds: 2),
        onTimeout: () {
          process.kill(ProcessSignal.sigkill);
          return -1;
        },
      );
    }
    try {
      await _directory?.delete(recursive: true);
    } on FileSystemException catch (error) {
      debugPrint('iOS Tunnel cleanup: $error');
    }
    _directory = null;
    _starting = null;
    _failure = null;
  }
}
