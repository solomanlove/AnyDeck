import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../process/bounded_process.dart';
import '../../process/posix_executable_access.dart';
import '../../process/windows_device_tools.dart';
import '../emulator_ide_service.dart';
import 'deveco_emulator.dart';

/// 华为 DevEco 模拟器管理服务。
class DevEcoEmulatorService {
  const DevEcoEmulatorService({
    this._runProcess = _runCommand,
    this._startDetached = _launch,
    this._platform,
    this._environment,
    this._applicationDirectories,
  });

  static const _appNames = ['DevEco-Studio', 'DevEco Studio'];
  final EmulatorIdeCommandRunner _runProcess;
  final Future<void> Function(String, List<String>) _startDetached;

  static Future<void> _launch(String cli, List<String> args) async {
    await Process.start(cli, args, mode: ProcessStartMode.detached);
  }

  // 每条实例详情包含屏幕与镜像配置，多台实例可能超过默认的 64 KiB。
  static Future<ProcessResult> _runCommand(
    String cli,
    List<String> args, {
    required Duration timeout,
  }) => runBoundedProcess(
    cli,
    args,
    timeout: timeout,
    maxOutputBytes: 4 * 1024 * 1024,
  );

  final TargetPlatform? _platform;
  final Map<String, String>? _environment;
  Map<String, String> get _env => _environment ?? Platform.environment;
  final List<String>? _applicationDirectories;

  bool get _windows => (_platform ?? defaultTargetPlatform) == TargetPlatform.windows;

  /// Windows 直接检查安装目录，不调用 macOS 的应用包探测。
  bool get supportsStudioDetection =>
      _windows || (_platform ?? defaultTargetPlatform) == TargetPlatform.macOS;

  Iterable<String> get _windowsRoots sync* {
    yield* _applicationDirectories ?? windowsStudioRoots(_env);
    for (final raw in (_env['PATH'] ?? '').split(';')) {
      final dir = raw.replaceAll('"', '').replaceAll('\\', '/');
      if (dir.isEmpty || !Directory(dir).isAbsolute) continue;
      if (dir.toLowerCase().endsWith('/bin')) yield Directory(dir).parent.path;
    }
  }

  /// 只匹配 DevEco 工具目录，避免 Windows 忽略大小写而选中 Android emulator.exe。
  Future<String?> _windowsCli() async {
    final candidates = <String>{
      for (final root in _windowsRoots) '$root/tools/emulator',
      if (_env['DEVECO_SDK_HOME'] case final home? when home.isNotEmpty)
        '$home/../tools/emulator',
      for (final raw in (_env['PATH'] ?? '').split(';'))
        raw.replaceAll('"', '').replaceAll('\\', '/').replaceFirst(RegExp(r'/+$'), ''),
    };
    for (final dir in candidates) {
      if (!Directory(dir).isAbsolute) continue;
      final normalized = dir.toLowerCase();
      if (!normalized.endsWith('/tools/emulator') &&
          !normalized.endsWith('/command-line-tools/emulator') &&
          !normalized.endsWith('/commandlinetools/emulator')) {
        continue;
      }
      final file = File('$dir/Emulator.exe');
      if (await file.exists()) return file.path;
    }
    return null;
  }

  /// 使用独立 Command Line Tools 查询实例，缺少 CLI 时兼容旧目录布局。
  Future<DevEcoEmulatorInventory> fetchEmulators() async {
    final cli = await _findCli();
    if (cli == null && _windows) return DevEcoEmulatorInventory([]);
    if (cli == null) return DevEcoEmulatorInventory(await _scanDirectories());

    return DevEcoEmulatorInventory(await _listInstances(cli), cliPath: cli);
  }

  Future<List<DevEcoEmulator>> _listInstances(String cli) async {
    final result = await _runProcess(cli, [
      '-list',
      '-details',
    ], timeout: const Duration(seconds: 15));
    if (result.exitCode != 0) {
      throw ProcessException(
        cli,
        ['-list', '-details'],
        result.stderr.toString(),
        result.exitCode,
      );
    }
    final output = result.stdout.toString().trim();
    // 真实 CLI 在没有实例时输出 [Empty]，有实例时返回 JSON 数组。
    final rows = output == '[Empty]' ? [] : jsonDecode(output);
    if (rows is! List) throw const FormatException('Expected emulator list');
    final items = <DevEcoEmulator>[];
    for (final row in rows) {
      if (row is! Map ||
          row['name'] is! String ||
          (row['name'] as String).trim().isEmpty) {
        throw const FormatException('Missing emulator name');
      }
      items.add(
        DevEcoEmulator(
          id: row['uuid'] as String?,
          name: row['name'] as String,
          apiVersion: (row['os.osVersion'] ?? row['os.apiVersion'] ?? '—')
              .toString(),
          deviceType: (row['deviceType'] ?? '—').toString(),
          state: switch (row['isRunning'].toString().toLowerCase()) {
            'true' => 'Running',
            'false' => 'Stopped',
            _ => 'Unknown',
          },
          configPath: row['instancePath'] as String?,
        ),
      );
    }
    return items;
  }

  /// 按宿主定位 DevEco 工具包内的可执行文件。
  Future<String?> _findCli() async {
    if (_windows) return _windowsCli();
    if (!supportsStudioDetection) return null;
    final dirs = <String>{
      for (final dir in (_env['PATH'] ?? '').split(':'))
        if (dir.startsWith('/')) ...[
          dir,
          if (dir.endsWith('/bin')) '${Directory(dir).parent.path}/emulator',
        ],
      if (_env['HOME'] case final home? when home.isNotEmpty)
        '$home/development/command-line-tools/emulator',
    };
    for (final dir in dirs) {
      final path = '$dir/Emulator.app/Contents/emulator/Emulator';
      if (await File(path).exists() && canExecutePosixFile(path)) return path;
    }
    return null;
  }

  /// 通过列出该实例的同一 CLI 提交启停请求，实例名称作为单个参数传递。
  Future<bool> setRunning(
    String cli,
    String name, {
    required bool running,
  }) async {
    try {
      if (running) {
        // 模拟器窗口可能长期存活，启动后独立于 AnyDeck 和探测命令的超时。
        await _startDetached(cli, ['-start', name]);
      } else {
        final result = await _runProcess(cli, [
          '-stop',
          name,
        ], timeout: const Duration(seconds: 15));
        if (result.exitCode != 0) return false;
      }
      // CLI 停止失败时也可能返回 0，按实例状态确认结果。
      final expected = running ? 'Running' : 'Stopped';
      final elapsed = Stopwatch()..start();
      do {
        final instances = await _listInstances(cli);
        final instance = instances
            .where((item) => item.name == name)
            .firstOrNull;
        if (instance == null) return false;
        if (instance.state == expected) return true;
        await Future<void>.delayed(const Duration(seconds: 1));
      } while (elapsed.elapsed < const Duration(seconds: 15));
      return false;
    } on Exception catch (error) {
      debugPrint('DevEco emulator command failed: $error');
      return false;
    }
  }

  Future<List<DevEcoEmulator>> _scanDirectories() async {
    final List<DevEcoEmulator> emulators = [];

    try {
      // 1. 扫描 DevEco 常见模拟器镜像/配置目录
      final userHome = _env['HOME'] ?? '';
      final candidateDirs = [
        Directory('$userHome/Library/Huawei/Sdk/hmscore/emulator'),
        Directory('$userHome/Library/Huawei/Sdk/openharmony/emulator'),
        Directory('$userHome/.Huawei/DevEcoStudio/emulator'),
      ];

      for (final dir in candidateDirs) {
        if (await dir.exists()) {
          final entries = await dir.list().toList();
          for (final entry in entries) {
            if (entry is Directory) {
              final dirName = entry.path.split(Platform.pathSeparator).last;
              if (dirName.startsWith('.')) continue;
              emulators.add(
                DevEcoEmulator(
                  name: dirName,
                  apiVersion: 'HarmonyOS NEXT',
                  deviceType: 'Phone',
                  state: 'Stopped',
                  configPath: entry.path,
                ),
              );
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Error scanning DevEco emulators: $e');
    }

    return emulators;
  }

  /// 先检查常用安装目录，再查询 Spotlight 中已索引的自定义位置。
  Future<String?> findDevEcoStudio() async {
    if (_windows) {
      for (final root in _windowsRoots) {
        final executable = File('$root/bin/devecostudio64.exe');
        if (executable.isAbsolute && await executable.exists()) return executable.path;
      }
      return null;
    }
    if (!supportsStudioDetection) return null;
    return EmulatorIdeService(
      runProcess: _runProcess,
      applicationDirectories: _applicationDirectories,
    ).findMacApplication(appNames: _appNames);
  }

  /// 空态使用探测到的应用路径，列表工具栏沿用应用名称启动。
  Future<bool> openDevEcoStudio({String? appPath}) async {
    try {
      if (_windows) {
        final path = appPath ?? await findDevEcoStudio();
        if (path == null || !File(path).isAbsolute) return false;
        await _startDetached(path, []);
        return true;
      }
      final applications = appPath == null ? _appNames : [appPath];
      for (final application in applications) {
        final result = await _runProcess('open', [
          '-a',
          application,
        ], timeout: const Duration(seconds: 5));
        if (result.exitCode == 0) return true;
      }
      return false;
    } catch (e) {
      debugPrint('Failed to open DevEco Studio: $e');
      return false;
    }
  }

  /// 打开指定的配置文件或数据目录
  Future<void> openFolder(String path) async {
    try {
      if (_windows) {
        final root = _env['SystemRoot'];
        if (root != null && File(path).isAbsolute) {
          await _startDetached('$root/explorer.exe', [path]);
        }
        return;
      }
      await Process.run('open', [path]);
    } catch (e) {
      debugPrint('Failed to open folder $path: $e');
    }
  }
}
