import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/config/app_build_version.dart';
import 'anydeck_release.dart';
import 'macos_update_installer.dart';
import 'update_download.dart';

/// 主窗口共享更新任务，关闭弹窗后下载继续，再次打开可查看进度或安装。
final appUpdateControllerProvider = Provider((ref) => AppUpdateController());

enum UpdatePhase {
  checking,
  available,
  downloading,
  ready,
  installing,
  checkFailed,
  downloadFailed,
  installFailed,
}

/// 串行执行检查、下载和重启交接，可在弹窗切换期间持续报告进度。
class AppUpdateController extends ChangeNotifier {
  AppUpdateController({
    this.currentVersion = appBuildVersion,
    this.check = AnyDeckRelease.latest,
    this.download = downloadUpdate,
    this.install = restartWithUpdate,
  });

  final String currentVersion;
  final Future<AnyDeckRelease> Function() check;
  final Future<File> Function(UpdateArchive, void Function(int)) download;
  final Future<void> Function(
    File,
    AnyDeckRelease,
    String,
    Future<void> Function(),
  )
  install;

  AnyDeckRelease? release;
  UpdatePhase phase = UpdatePhase.checking;
  int percent = 0;
  File? _archive;
  bool _checking = false;

  /// 复用进行中或已校验的任务，其余情况每次点击重新查询稳定版。
  Future<void> checkForUpdate() async {
    if (_checking || _archive != null || phase == UpdatePhase.installing) {
      return;
    }
    _checking = true;
    release = null;
    percent = 0;
    _setPhase(UpdatePhase.checking);
    try {
      final found = await check();
      release = found;
      final comparison = found.compareToInstalled(currentVersion);
      if (comparison == null) throw const FormatException('local version');
      if (comparison <= 0 || found.archive == null) {
        _setPhase(UpdatePhase.available);
        return;
      }
      _setPhase(UpdatePhase.downloading);
      _archive = await download(found.archive!, (value) {
        percent = value;
        notifyListeners();
      });
      _setPhase(UpdatePhase.ready);
    } catch (error) {
      debugPrint('AnyDeck update ${phase.name} failed: ${error.runtimeType}');
      _setPhase(
        phase == UpdatePhase.downloading
            ? UpdatePhase.downloadFailed
            : UpdatePhase.checkFailed,
      );
    } finally {
      _checking = false;
    }
  }

  Future<void> restart(Future<void> Function() quit) async {
    final archive = _archive;
    if (archive == null || phase == UpdatePhase.installing) return;
    _setPhase(UpdatePhase.installing);
    try {
      await install(archive, release!, currentVersion, quit);
    } catch (error) {
      final reason = error is ProcessException
          ? 'helper exit ${error.errorCode}'
          : error.runtimeType;
      debugPrint('AnyDeck update installation failed: $reason');
      // 文件或签名发生变化后，下一次重试必须重新下载和校验。
      _archive = null;
      try {
        await discardUpdate(archive);
      } on FileSystemException {
        // 临时目录由系统回收，清理失败不阻止重试。
      }
      _setPhase(UpdatePhase.installFailed);
    }
  }

  void _setPhase(UpdatePhase next) {
    phase = next;
    notifyListeners();
  }
}
