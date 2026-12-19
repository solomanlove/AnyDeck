// Windows 安装交接只在用户确认后执行，后台检查和下载不启动安装程序。
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';

import 'anydeck_release.dart';

/// 按当前用户运行安装向导，保留安装位置选择和取消操作。
Future<void> _launchSetup(File file) async {
  if (!Platform.isWindows) throw UnsupportedError('Windows setup');
  await Process.start(
    file.absolute.path,
    const [],
    workingDirectory: file.absolute.parent.path,
    mode: ProcessStartMode.detached,
  );
}

/// 下载完成到用户点击之间缓存可能已经变化，交接前再次核对版本和摘要。
Future<void> installWindowsUpdate(
  File file,
  AnyDeckRelease release,
  String currentVersion,
  Future<void> Function() quit, {
  Future<void> Function(File) launch = _launchSetup,
}) async {
  final asset = release.archive;
  if (asset == null ||
      !release.isWindowsSetup ||
      asset.uri != release.installer ||
      (release.compareToInstalled(currentVersion) ?? 0) <= 0 ||
      file.uri.pathSegments.last != 'update.exe' ||
      await FileSystemEntity.type(file.path, followLinks: false) !=
          FileSystemEntityType.file ||
      await file.length() != asset.size) {
    throw const FormatException('Windows setup');
  }
  final path = file.absolute.path;
  final digest = await Isolate.run(
    () async => (await sha256.bind(File(path).openRead()).single).toString(),
  );
  if (digest != asset.digest) throw const FormatException('SHA-256');
  await launch(file);
  await quit();
}
