import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/config/app_build_version.dart';
import 'anydeck_release.dart';
import 'macos_update_installer.dart';
import 'update_download.dart';
import 'update_download_store.dart';
import 'update_http_client.dart';
import 'windows_update_installer.dart';

/// 分平台选择安装程序。macOS 沿用签名验证和退出交接。
Future<void> _installDesktopUpdate(
  File archive,
  AnyDeckRelease release,
  String currentVersion,
  Future<void> Function() quit,
) => Platform.isWindows
    ? installWindowsUpdate(archive, release, currentVersion, quit)
    : restartWithUpdate(archive, release, currentVersion, quit);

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
  connecting,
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
    this.install = _installDesktopUpdate,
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
  bool timedOut = false;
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

  /// 每次启动只查询一次。查询返回时再次读取开关，避免关闭后开始新下载。
  Future<void> checkOnHome({required bool Function() enabled}) async {
    if (!enabled() || _handledHomePrompt) return;
    await (_homeCheck ??= _refresh());
    if (enabled() && !_handledHomePrompt) {
      unawaited(downloadAvailable());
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
        phase == UpdatePhase.connecting ||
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
      _setPhase(UpdatePhase.checkFailed, timedOut: isUpdateTimeout(error));
    }
  }

  /// 首页弹窗确认后使用已找到的附件，避免再次请求 Release。
  Future<void> downloadAvailable() async {
    final asset = release?.archive;
    if (phase != UpdatePhase.available || newVersion == null || asset == null) {
      return;
    }
    percent = 0;
    _setPhase(UpdatePhase.connecting);
    try {
      _archive = await download(asset, (value) {
        percent = value;
        _setPhase(UpdatePhase.downloading);
      });
      _setPhase(UpdatePhase.ready);
    } on UpdateDownloadInterrupted catch (error) {
      percent = error.savedBytes * 100 ~/ asset.size;
      _setPhase(UpdatePhase.paused, timedOut: error.timedOut);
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

  void _setPhase(UpdatePhase next, {bool timedOut = false}) {
    phase = next;
    this.timedOut = timedOut;
    notifyListeners();
  }
}
