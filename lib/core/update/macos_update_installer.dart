import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'anydeck_release.dart';
import 'update_download.dart';

/// 只在签名、版本、架构与安装位置预检通过后，才请求主窗口执行正常退出流程。
Future<void> restartWithUpdate(
  File archive,
  AnyDeckRelease release,
  String currentVersion,
  Future<void> Function() quit,
) async {
  final contents = File(Platform.resolvedExecutable).parent.parent;
  final helper = '${contents.path}/Helpers/anydeck-updater';
  final process = await Process.start(helper, [
    archive.path,
    release.archive!.digest,
    currentVersion,
    release.version.toString(),
    '$pid',
  ]);
  final errors = process.stderr.transform(utf8.decoder).join();
  final response = await process.stdout
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .firstWhere((_) => true, orElse: () => '')
      .timeout(
        const Duration(minutes: 3),
        onTimeout: () {
          process.kill();
          throw TimeoutException('update preparation');
        },
      );
  if (response != 'READY') {
    throw ProcessException(helper, [], await errors, await process.exitCode);
  }
  // Helper 已持有独立副本。退出失败时显式撤销交接，避免用户稍后正常退出时触发安装。
  try {
    await discardUpdate(archive);
    await quit();
    throw StateError('Application did not exit');
  } finally {
    // 正常退出会结束当前进程，仅退出回调返回或抛错时可以运行到这里。
    process.stdin.writeln('cancel');
    await process.stdin.close();
  }
}
