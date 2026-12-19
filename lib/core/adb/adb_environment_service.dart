import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../process/tool_path_resolver.dart';
import '../process/tool_path_settings.dart';
import '../process/bounded_process.dart';
import '../providers/app_providers.dart';
import '../../features/devices/widgets/adb_environment_dialog.dart';
import 'platform_tools_download.dart';
import 'platform_tools_package.dart';

/// ADB 环境检测与可用状态枚举。
enum AdbEnvironmentStatus {
  /// 尚未检测
  unknown,
  /// 正在执行检测
  checking,
  /// 环境已就绪（可正常执行 ADB 命令）
  ready,
  /// 未检测到 ADB 环境（需要引导或一键安装）
  missing,
  /// 正在下载官方 Platform-Tools
  downloading,
  /// 正在解压与配置权限
  extracting,
  /// 安装或配置失败
  failed,
}

/// ADB 环境详细信息状态模型。
class AdbEnvironmentInfo {
  const AdbEnvironmentInfo({
    required this.status,
    this.version = '',
    this.adbPath = '',
    this.downloadProgress = 0.0,
    this.transfer,
    this.errorMessage = '',
  });

  final AdbEnvironmentStatus status;
  final String version;
  final String adbPath;
  final double downloadProgress;
  final PlatformToolsProgress? transfer;
  final String errorMessage;

  bool get isReady => status == AdbEnvironmentStatus.ready;
  bool get isMissing => status == AdbEnvironmentStatus.missing;
  bool get isBusy =>
      status == AdbEnvironmentStatus.checking ||
      status == AdbEnvironmentStatus.downloading ||
      status == AdbEnvironmentStatus.extracting;

  AdbEnvironmentInfo copyWith({
    AdbEnvironmentStatus? status,
    String? version,
    String? adbPath,
    double? downloadProgress,
    String? errorMessage,
  }) {
    return AdbEnvironmentInfo(
      status: status ?? this.status,
      version: version ?? this.version,
      adbPath: adbPath ?? this.adbPath,
      downloadProgress: downloadProgress ?? this.downloadProgress,
      transfer: transfer,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

/// ADB 环境自检与一键下载安装核心服务。
///
/// 启动时仅通过 `adb --version` 自检。用户发起安装后才自动选源下载
/// Platform-Tools，验证完整性和可执行性后安装到应用目录。
class AdbEnvironmentService {
  AdbEnvironmentService();

  /// 执行 `adb --version` 检测当前环境是否可用
  Future<AdbEnvironmentInfo> checkEnvironment() async {
    try {
      final adbPath = resolveToolPath('adb');
      // Windows 已搜索 SDK 和 PATH，缺失时进入安装引导，避免执行裸命令。
      if (Platform.isWindows && !await isToolPathAvailable('adb', adbPath)) {
        return const AdbEnvironmentInfo(status: AdbEnvironmentStatus.missing);
      }
      final result = await runBoundedProcess(
        adbPath,
        ['--version'],
      );

      if (result.exitCode == 0) {
        final output = (result.stdout as String).trim();
        final firstLine = output.split('\n').firstOrNull ?? output;
        return AdbEnvironmentInfo(
          status: AdbEnvironmentStatus.ready,
          version: firstLine,
          adbPath: adbPath,
        );
      } else {
        return AdbEnvironmentInfo(
          status: AdbEnvironmentStatus.missing,
          errorMessage: result.stderr.toString().trim(),
        );
      }
    } catch (e) {
      return AdbEnvironmentInfo(
        status: AdbEnvironmentStatus.missing,
        errorMessage: e.toString(),
      );
    }
  }

  /// 下载和自检都在临时目录完成，失败时原有 ADB 仍可用。
  Future<AdbEnvironmentInfo> downloadAndInstall({
    required void Function(PlatformToolsProgress) onProgress,
    required void Function() onExtracting,
  }) async {
    Directory? staging;
    Directory? backup;
    try {
      final support = await getApplicationSupportDirectory();
      final tools = Directory('${support.path}/tools');
      await tools.create(recursive: true);
      staging = await tools.createTemp('adb-download-');
      final archive = await const PlatformToolsDownload().download(
        staging,
        PlatformToolsPackage.forSystem(Platform.operatingSystem),
        onProgress,
      );
      onExtracting();
      await _extract(archive, staging);

      final name = Platform.isWindows ? 'adb.exe' : 'adb';
      final unpacked = Directory('${staging.path}/platform-tools');
      final binary = '${unpacked.path}/$name';
      if (!Platform.isWindows) await _run('chmod', ['+x', binary]);
      final verify = await _run(binary, ['--version']);

      // 同卷重命名，切换失败时还原旧目录。若还原也失败则保留备份。
      final target = Directory('${tools.path}/platform-tools');
      if (await target.exists()) {
        backup = await target.rename('${staging.path}/previous');
      }
      try {
        await unpacked.rename(target.path);
      } catch (_) {
        await backup?.rename(target.path);
        backup = null;
        rethrow;
      }
      backup = null;
      final adbPath = '${target.path}/$name';
      registerCustomToolPath('adb', adbPath);
      return AdbEnvironmentInfo(
        status: AdbEnvironmentStatus.ready,
        version: (verify.stdout as String).trim().split('\n').first,
        adbPath: adbPath,
      );
    } catch (e) {
      return AdbEnvironmentInfo(
        status: AdbEnvironmentStatus.failed,
        errorMessage: e.toString(),
      );
    } finally {
      if (backup == null) {
        try {
          await staging?.delete(recursive: true);
        } on FileSystemException {
          // 被系统占用的临时文件不改变安装结果。
        }
      }
    }
  }

  /// 解压命令使用独立参数，Windows 备用命令用单引号字面量处理特殊路径。
  Future<void> _extract(File archive, Directory staging) async {
    final tar = ['-xf', archive.path, '-C', staging.path];
    if (Platform.isWindows) {
      try {
        await _run('tar', tar);
      } on ProcessException {
        String literal(String path) => "'${path.replaceAll("'", "''")}'";
        await _run('powershell', [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          'Expand-Archive -LiteralPath ${literal(archive.path)} '
              '-DestinationPath ${literal(staging.path)} -Force -ErrorAction Stop',
        ]);
      }
    } else {
      try {
        await _run('unzip', ['-o', archive.path, '-d', staging.path]);
      } on ProcessException {
        await _run('tar', tar);
      }
    }
  }

  Future<ProcessResult> _run(String tool, List<String> args) async {
    final result = await runBoundedProcess(
      tool,
      args,
      timeout: const Duration(seconds: 15),
    );
    if (result.exitCode != 0) {
      throw ProcessException(
        tool,
        args,
        result.stderr.toString(),
        result.exitCode,
      );
    }
    return result;
  }
}

/// ADB 环境状态 Notifier 控制器。
class AdbEnvironmentNotifier extends Notifier<AdbEnvironmentInfo> {
  final AdbEnvironmentService _service = AdbEnvironmentService();
  bool _hasPromptedThisSession = false;

  /// 启动诊断和安装引导共用一次版本探测，手动复查仍调用 check。
  late final Future<AdbEnvironmentInfo> startupCheck = check();

  @override
  AdbEnvironmentInfo build() {
    return const AdbEnvironmentInfo(status: AdbEnvironmentStatus.unknown);
  }

  /// 异步执行环境检测
  Future<AdbEnvironmentInfo> check() async {
    if (state.isBusy) return state;
    state = state.copyWith(status: AdbEnvironmentStatus.checking);
    final result = await _service.checkEnvironment();
    if (ref.mounted) state = result;
    return result;
  }

  /// 开发者选项测试专用：模拟 ADB 缺失状态，以便测试弹窗展示与一键下载逻辑
  void simulateMissing() {
    state = const AdbEnvironmentInfo(
      status: AdbEnvironmentStatus.missing,
      errorMessage: '开发者选项测试：模拟未找到 adb 命令',
    );
  }

  /// 启动时自检；若 ADB 缺失且本会话未弹出过提示，则弹出引导下载弹窗
  Future<void> checkAndPromptIfNeeded(BuildContext context) async {
    if (_hasPromptedThisSession) return;
    final info = await startupCheck;
    if (!context.mounted) return;

    if (info.isMissing && !_hasPromptedThisSession) {
      _hasPromptedThisSession = true;
      await AdbEnvironmentDialog.show(context);
    }
  }

  /// 执行一键下载安装
  Future<bool> downloadAndInstall() async {
    if (state.isBusy) return false;
    state = const AdbEnvironmentInfo(status: AdbEnvironmentStatus.downloading);
    final result = await _service.downloadAndInstall(
      onProgress: (transfer) {
        if (!ref.mounted) return;
        state = AdbEnvironmentInfo(
          status: AdbEnvironmentStatus.downloading,
          transfer: transfer,
          downloadProgress: transfer.received / transfer.total,
        );
      },
      onExtracting: () {
        if (!ref.mounted) return;
        state = const AdbEnvironmentInfo(
          status: AdbEnvironmentStatus.extracting,
          downloadProgress: 1,
        );
      },
    );

    if (!ref.mounted) return false;
    state = result;
    if (result.isReady) {
      // 刷新 ADB 服务并触发设备轮询，让设备列表立即开始工作
      ref.invalidate(adbServiceProvider);
      ref.read(devicePollingControllerProvider).trigger();
      return true;
    }
    return false;
  }
}

/// 全局 ADB 环境状态 Riverpod Provider。
final adbEnvironmentProvider =
    NotifierProvider<AdbEnvironmentNotifier, AdbEnvironmentInfo>(
      AdbEnvironmentNotifier.new,
    );
