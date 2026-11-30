import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/config/app_build_version.dart';
import 'anydeck_release.dart';
import 'macos_update_installer.dart';
import 'update_download.dart';
import 'update_download_store.dart';

/// 主窗口共享更新任务，关闭弹窗后下载继续，再次打开可查看进度或安装。
final appUpdateControllerProvider = Provider((ref) => AppUpdateController());

/// 只在可用版本改变时刷新导航标记，下载进度由弹窗自行订阅。
final availableUpdateVersionProvider = Provider<String?>((ref) {
  final controller = ref.watch(appUpdateControllerProvider);
  final version = controller.newVersion;
  void changed() {
    if (controller.newVersion != version) ref.invalidateSelf();
  }

  controller.addListener(changed);
  ref.onDispose(() => controller.removeListener(changed));
  return version;
});

enum UpdatePhase {
  checking,
  available,
  downloading,
  ready,
  installing,
  checkFailed,
  downloadFailed,
  paused,
  installFailed,
}

/// 串行执行检查、下载和重启交接，可在弹窗切换期间持续报告进度。
class AppUpdateController extends ChangeNotifier {
  AppUpdateController({
    this.currentVersion = appBuildVersion,
    this.check = AnyDeckRelease.latest,
    this.download = downloadUpdate,
    this.hasPending = hasPendingUpdate,
    this.install = restartWithUpdate,
  });

  final String currentVersion;
  final Future<AnyDeckRelease> Function() check;
  final Future<bool> Function(UpdateArchive) hasPending;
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
  Future<void>? _lookup;
  Future<void>? _homeCheck;
  bool _handledHomePrompt = false;

  String? get newVersion {
    final found = release;
    if (found == null || (found.compareToInstalled(currentVersion) ?? 0) <= 0) {
      return null;
    }
    return 'v${found.version}';
  }

  /// 首页只自动恢复用户已开始、且仍匹配当前 Release 的任务。
  Future<void> checkOnHome() => _homeCheck ??= _handledHomePrompt
      ? Future<void>.value()
      : _checkAndResume();

  Future<void> _checkAndResume() async {
    await _refresh();
    final asset = release?.archive;
    if (_handledHomePrompt ||
        phase != UpdatePhase.available ||
        newVersion == null ||
        asset == null) {
      return;
    }
    try {
      final pending = await hasPending(asset);
      if (pending &&
          !_handledHomePrompt &&
          identical(release?.archive, asset)) {
        unawaited(downloadAvailable());
      }
    } catch (error) {
      debugPrint('AnyDeck update cache lookup failed: ${error.runtimeType}');
    }
  }

  bool takeHomePrompt() {
    if (_handledHomePrompt ||
        newVersion == null ||
        phase == UpdatePhase.checkFailed) {
      return false;
    }
    _handledHomePrompt = true;
    return true;
  }

  /// 手动检查与首页共享进行中的查询，手动入口延续发现新版即下载的行为。
  Future<void> checkForUpdate() async {
    _handledHomePrompt = true;
    if (_archive != null ||
        phase == UpdatePhase.downloading ||
        phase == UpdatePhase.installing) {
      return;
    }
    await _refresh();
    await downloadAvailable();
  }

  Future<void> _refresh() =>
      _lookup ??= _query().whenComplete(() => _lookup = null);

  Future<void> _query() async {
    _setPhase(UpdatePhase.checking);
    try {
      final found = await check();
      if (found.compareToInstalled(currentVersion) == null) {
        throw const FormatException('local version');
      }
      release = found;
      _setPhase(UpdatePhase.available);
    } catch (error) {
      debugPrint('AnyDeck update checking failed: ${error.runtimeType}');
      _setPhase(UpdatePhase.checkFailed);
    }
  }

  /// 首页弹窗确认后使用已找到的附件，避免再次请求 Release。
  Future<void> downloadAvailable() async {
    final asset = release?.archive;
    if (phase != UpdatePhase.available || newVersion == null || asset == null) {
      return;
    }
    percent = 0;
    _setPhase(UpdatePhase.downloading);
    try {
      _archive = await download(asset, (value) {
        percent = value;
        notifyListeners();
      });
      _setPhase(UpdatePhase.ready);
    } on UpdateDownloadInterrupted catch (error) {
      percent = error.savedBytes * 100 ~/ asset.size;
      _setPhase(UpdatePhase.paused);
    } catch (error) {
      debugPrint('AnyDeck update downloading failed: ${error.runtimeType}');
      _setPhase(UpdatePhase.downloadFailed);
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
        // 清理失败时，下次下载会重新校验缓存。
      }
      _setPhase(UpdatePhase.installFailed);
    }
  }

  void _setPhase(UpdatePhase next) {
    phase = next;
    notifyListeners();
  }
}
