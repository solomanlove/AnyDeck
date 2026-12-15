import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../adb/adb_result.dart';
import '../adb/adb_service.dart';
import 'app_data_progress.dart';

/// 应用数据备份门面，按 Android 版本和权限能力选择可行的数据导出/恢复路径。
class AppDataBackupService {
  AppDataBackupService(this._adb);

  final AdbService _adb;

  static const _operationTimeout = Duration(minutes: 10);
  static final _packageNamePattern = RegExp(r'^[A-Za-z0-9_.]+$');

  Future<AdbResult> backupData(
    String deviceId,
    String packageName,
    String directory, {
    String? displayName,
    String? versionName,
    AppDataProgressCallback? onProgress,
  }) async {
    if (!_isSafePackageName(packageName)) {
      return const AdbResult(exitCode: 2, stdout: '', stderr: '包名不合法，已取消备份');
    }

    onProgress?.call(const AppDataProgress(AppDataStage.checking));
    final sdk = await _readSdkVersion(deviceId);
    final useLegacyBackup = sdk != null && sdk <= 30;
    final extension = useLegacyBackup ? 'ab' : 'tar';
    final localPath = _buildLocalBackupPath(
      directory,
      packageName,
      displayName: displayName,
      versionName: versionName,
      extension: extension,
    );

    if (useLegacyBackup) {
      onProgress?.call(const AppDataProgress(AppDataStage.legacy));
      final legacyResult = await _legacyBackup(
        deviceId,
        packageName,
        localPath,
      );
      if (legacyResult.isSuccess && _isUsableLocalFile(localPath)) {
        return AdbResult(
          exitCode: 0,
          stdout: localPath,
          stderr: legacyResult.stderr,
        );
      }
      final fallbackPath = _buildLocalBackupPath(
        directory,
        packageName,
        displayName: displayName,
        versionName: versionName,
        extension: 'tar',
      );
      final fallbackResult = await _backupDataAsTar(
        deviceId,
        packageName,
        fallbackPath,
        sdk,
        onProgress,
      );
      // 旧命令退出码为零但未生成文件时，不能覆盖 tar 备份的失败结果。
      return fallbackResult.isSuccess || legacyResult.isSuccess
          ? fallbackResult
          : _appendSystemHint(legacyResult, sdk);
    }

    return _backupDataAsTar(deviceId, packageName, localPath, sdk, onProgress);
  }

  Future<AdbResult> _backupDataAsTar(
    String deviceId,
    String packageName,
    String localPath,
    int? sdk,
    AppDataProgressCallback? onProgress,
  ) async {
    final runAsResult = await _streamTar(
      deviceId,
      packageName,
      localPath,
      restoring: false,
      onProgress: onProgress,
    );
    if (runAsResult.isSuccess && _isUsableLocalFile(localPath)) {
      return AdbResult(
        exitCode: 0,
        stdout: localPath,
        stderr: runAsResult.stderr,
      );
    }

    final rootResult = await _backupWithRoot(
      deviceId,
      packageName,
      localPath,
      onProgress,
    );
    if (rootResult.isSuccess && _isUsableLocalFile(localPath)) {
      return AdbResult(
        exitCode: 0,
        stdout: localPath,
        stderr: rootResult.stderr,
      );
    }

    return _mergeFailure(
      primary: runAsResult,
      fallback: rootResult,
      sdk: sdk,
      action: '备份',
    );
  }

  Future<AdbResult> restoreData(
    String deviceId,
    String packageName,
    String localPath, {
    AppDataProgressCallback? onProgress,
  }) async {
    if (!_isSafePackageName(packageName)) {
      return const AdbResult(exitCode: 2, stdout: '', stderr: '包名不合法，已取消恢复');
    }
    if (!File(localPath).existsSync()) {
      return AdbResult(exitCode: 2, stdout: '', stderr: '备份文件不存在: $localPath');
    }

    onProgress?.call(const AppDataProgress(AppDataStage.checking));
    final sdk = await _readSdkVersion(deviceId);
    if (localPath.toLowerCase().endsWith('.ab')) {
      onProgress?.call(const AppDataProgress(AppDataStage.legacy));
      final result = await _legacyRestore(deviceId, localPath);
      return result.isSuccess ? result : _appendSystemHint(result, sdk);
    }

    final runAsResult = await _streamTar(
      deviceId,
      packageName,
      localPath,
      restoring: true,
      onProgress: onProgress,
    );
    if (runAsResult.isSuccess) {
      return runAsResult;
    }

    final rootResult = await _restoreWithRoot(
      deviceId,
      packageName,
      localPath,
      onProgress,
    );
    if (rootResult.isSuccess) {
      return rootResult;
    }

    return _mergeFailure(
      primary: runAsResult,
      fallback: rootResult,
      sdk: sdk,
      action: '恢复',
    );
  }

  Future<int?> _readSdkVersion(String deviceId) async {
    final result = await _adb.shellArgs(deviceId, [
      'getprop',
      'ro.build.version.sdk',
    ]);
    if (!result.isSuccess) {
      return null;
    }
    return int.tryParse(result.stdout.trim());
  }

  Future<AdbResult> _legacyBackup(
    String deviceId,
    String packageName,
    String localPath,
  ) {
    return _adb.run([
      '-s',
      deviceId,
      'backup',
      '-f',
      localPath,
      '-noapk',
      packageName,
    ], timeout: _operationTimeout);
  }

  Future<AdbResult> _legacyRestore(String deviceId, String localPath) {
    return _adb.run([
      '-s',
      deviceId,
      'restore',
      localPath,
    ], timeout: _operationTimeout);
  }

  Future<AdbResult> _backupWithRoot(
    String deviceId,
    String packageName,
    String localPath,
    AppDataProgressCallback? onProgress,
  ) async {
    final remotePath = _remoteTarPath(packageName);
    onProgress?.call(const AppDataProgress(AppDataStage.rootArchive));
    final tarResult = await _adb.shellArgs(deviceId, [
      'su',
      '-c',
      'tar -C /data/data/$packageName -cf $remotePath . && chmod 0644 $remotePath',
    ], timeout: _operationTimeout);
    if (!tarResult.isSuccess) {
      return tarResult;
    }

    try {
      onProgress?.call(const AppDataProgress(AppDataStage.rootDownload));
      return await _adb.run([
        '-s',
        deviceId,
        'pull',
        remotePath,
        localPath,
      ], timeout: _operationTimeout);
    } finally {
      onProgress?.call(const AppDataProgress(AppDataStage.finishing));
      await _adb.shellArgs(deviceId, ['rm', '-f', remotePath]);
    }
  }

  Future<AdbResult> _restoreWithRoot(
    String deviceId,
    String packageName,
    String localPath,
    AppDataProgressCallback? onProgress,
  ) async {
    final remotePath = _remoteTarPath(packageName);
    try {
      onProgress?.call(const AppDataProgress(AppDataStage.rootUpload));
      final pushResult = await _adb.run([
        '-s',
        deviceId,
        'push',
        localPath,
        remotePath,
      ], timeout: _operationTimeout);
      if (!pushResult.isSuccess) {
        return pushResult;
      }

      onProgress?.call(const AppDataProgress(AppDataStage.rootExtract));
      final ownerResult = await _adb.shellArgs(deviceId, [
        'su',
        '-c',
        'stat -c %u:%g /data/data/$packageName',
      ]);
      final owner = ownerResult.stdout.trim();
      final chownCommand = ownerResult.isSuccess && owner.isNotEmpty
          ? ' && chown -R $owner /data/data/$packageName'
          : '';
      return await _adb.shellArgs(deviceId, [
        'su',
        '-c',
        'tar -C /data/data/$packageName -xf $remotePath$chownCommand && restorecon -R /data/data/$packageName',
      ], timeout: _operationTimeout);
    } finally {
      // 上传中断也可能留下部分数据，只清理本次恢复的临时文件。
      onProgress?.call(const AppDataProgress(AppDataStage.finishing));
      await _adb.shellArgs(deviceId, ['rm', '-f', remotePath]);
    }
  }

  /// 两个方向共用同一条带背压的二进制管道，只计数，不缓存或解码 tar。
  Future<AdbResult> _streamTar(
    String deviceId,
    String packageName,
    String localPath, {
    required bool restoring,
    required AppDataProgressCallback? onProgress,
  }) async {
    Process? process;
    var active = true;
    try {
      final file = File(localPath);
      final total = restoring ? await file.length() : null;
      final stage = restoring
          ? AppDataStage.restoreStream
          : AppDataStage.backupStream;
      onProgress?.call(AppDataProgress(stage, totalBytes: total));
      process = await _adb.start([
        '-s',
        deviceId,
        restoring ? 'exec-in' : 'exec-out',
        'run-as',
        packageName,
        'tar',
        '-C',
        '/data/data/$packageName',
        restoring ? '-xf' : '-cf',
        '-',
        if (!restoring) '.',
      ]);
      final source = restoring ? file.openRead() : process.stdout;
      final sink = restoring ? process.stdin : file.openWrite();
      final elapsed = Stopwatch()..start();
      var transferred = 0;

      // 首块即时反馈，后续每 100 ms 至多刷新一次。末块交给收尾阶段展示。
      final counted = source.map((chunk) {
        final first = transferred == 0;
        transferred += chunk.length;
        if (active &&
            (total == null || transferred < total) &&
            (first || elapsed.elapsedMilliseconds >= 100)) {
          elapsed.reset();
          onProgress?.call(
            AppDataProgress(
              stage,
              transferredBytes: transferred,
              totalBytes: total,
            ),
          );
        }
        return chunk;
      });

      Future<void> transfer() async {
        try {
          await sink.addStream(counted);
        } finally {
          await sink.close();
        }
        if (active) {
          onProgress?.call(
            AppDataProgress(
              AppDataStage.finishing,
              transferredBytes: transferred,
              totalBytes: total,
            ),
          );
        }
      }

      // 管道错误与进程异常都必须上报，避免只凭 adb 的退出码提示恢复成功。
      final exit = process.exitCode;
      final errors = process.stderr.transform(utf8.decoder).join();
      await Future.wait<void>([
        exit,
        errors,
        if (restoring) process.stdout.drain<void>(),
        transfer(),
      ], eagerError: true).timeout(_operationTimeout);
      final code = await exit;
      return AdbResult(
        exitCode: code,
        stdout: code != 0 ? '' : (restoring ? '命令执行完成' : localPath),
        stderr: await errors,
      );
    } catch (error) {
      // 超时后管道可能仍有尾部事件，禁止覆盖下一次 Root 尝试的进度。
      active = false;
      process?.kill();
      await process?.exitCode.timeout(
        const Duration(seconds: 2),
        onTimeout: () {
          process?.kill(ProcessSignal.sigkill);
          return 124;
        },
      );
      if (error is TimeoutException) {
        return AdbResult(
          exitCode: 124,
          stdout: '',
          stderr: restoring ? '应用数据恢复超时' : '应用数据备份超时',
        );
      }
      if (error is ProcessException) {
        return AdbResult(exitCode: 127, stdout: '', stderr: error.message);
      }
      return AdbResult(exitCode: 1, stdout: '', stderr: error.toString());
    }
  }

  AdbResult _appendSystemHint(AdbResult result, int? sdk) {
    final hint = _systemVersionHint(sdk);
    return AdbResult(
      exitCode: result.exitCode,
      stdout: result.stdout,
      stderr: '${result.message}\n$hint',
    );
  }

  AdbResult _mergeFailure({
    required AdbResult primary,
    required AdbResult fallback,
    required int? sdk,
    required String action,
  }) {
    final hint = _systemVersionHint(sdk);
    final code = fallback.isSuccess ? primary.exitCode : fallback.exitCode;
    return AdbResult(
      exitCode: code == 0 ? 1 : code,
      stdout: '',
      stderr:
          '$action应用数据失败。\nrun-as: ${primary.message}\nroot: ${fallback.message}\n$hint',
    );
  }

  String _systemVersionHint(int? sdk) {
    if (sdk == null) {
      return '未能识别 Android API 级别；请确认设备在线，并检查应用是否 debuggable、设备是否 Root。';
    }
    if (sdk <= 30) {
      return 'Android API $sdk 优先使用 adb backup/restore，设备端需要手动确认，且应用 allowBackup=false 时会得到空备份。';
    }
    return 'Android API $sdk 已弱化/移除 legacy adb backup；非 debuggable 应用通常需要 Root 才能备份或恢复 /data/data。';
  }

  String _buildLocalBackupPath(
    String directory,
    String packageName, {
    String? displayName,
    String? versionName,
    required String extension,
  }) {
    final label = (displayName == null || displayName.isEmpty)
        ? packageName
        : displayName;
    final safeLabel = label.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final safeVersion = versionName == null || versionName.isEmpty
        ? ''
        : '_v${versionName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}';
    final timestamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '')
        .replaceAll('.', '');
    return '$directory/${safeLabel}_data$safeVersion.$timestamp.$extension';
  }

  String _remoteTarPath(String packageName) {
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    return '/data/local/tmp/adbmanage_${packageName}_$timestamp.tar';
  }

  bool _isUsableLocalFile(String path) {
    final file = File(path);
    return file.existsSync() && file.lengthSync() > 0;
  }

  bool _isSafePackageName(String packageName) {
    return _packageNamePattern.hasMatch(packageName);
  }
}
