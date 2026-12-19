import 'dart:io';

import 'bounded_process.dart';
import 'posix_executable_access.dart';
import 'windows_device_tools.dart';

/// 自定义工具绝对路径覆盖字典（如应用内一键下载的 platform-tools 路径）
final Map<String, String> customToolPaths = {};

/// 用户显式选择优先于应用自动下载的路径；恢复默认不会丢弃下载记录。
final Map<String, String> _userToolPaths = {};

String _toolKey(String toolName) => toolName == 'go-ios' ? 'ios' : toolName;

/// 应用持久化设置或跨窗口快照，既有服务随后解析到同一份路径。
void replaceUserToolPaths(Map<String, String> paths) {
  _userToolPaths
    ..clear()
    ..addAll(paths);
}

/// 原生 DAL 使用固定环境时，让自定义 CLI 配置优先。
bool hasUserToolPath(String toolName) =>
    _userToolPaths.containsKey(_toolKey(toolName));

/// 注册自定义工具绝对路径
void registerCustomToolPath(String toolName, String path) {
  customToolPaths[toolName] = path;
}

/// Windows 使用 path_provider 的应用支持目录，兼容旧目录和 Android Studio。
Iterable<String> windowsAdbCandidates(Map<String, String> env) sync* {
  final home = env['USERPROFILE'];
  final roaming = env['APPDATA'] ?? (home == null ? null : '$home/AppData/Roaming');
  final local = env['LOCALAPPDATA'] ?? (home == null ? null : '$home/AppData/Local');
  if (roaming != null && roaming.isNotEmpty) {
    yield '$roaming/github/AnyDeck/tools/platform-tools/adb.exe';
    yield '$roaming/AnyDeck/tools/platform-tools/adb.exe';
  }
  for (final sdk in {env['ANDROID_HOME'], env['ANDROID_SDK_ROOT']}) {
    if (sdk != null && sdk.isNotEmpty) yield '$sdk/platform-tools/adb.exe';
  }
  if (local != null && local.isNotEmpty) {
    yield '$local/Android/Sdk/platform-tools/adb.exe';
  }
}

/// 优先解析常见 Android 工具路径，找不到时回退到 PATH。
String resolveToolPath(String toolName) {
  final userPath = _userToolPaths[_toolKey(toolName)];
  if (userPath != null) return userPath;

  if (customToolPaths.containsKey(toolName)) {
    final custom = customToolPaths[toolName]!;
    if (File(custom).existsSync()) return custom;
  }

  final sdkRoot =
      Platform.environment['ANDROID_HOME'] ??
      Platform.environment['ANDROID_SDK_ROOT'];
  final home =
      Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];

  final candidates = <String>[
    if (Platform.isWindows) ...windowsDeviceTools(_toolKey(toolName), Platform.environment),
    // 优先检查应用内置下载的 platform-tools 工具目录
    if (toolName == 'adb' && Platform.isWindows)
      ...windowsAdbCandidates(Platform.environment),
    if (toolName == 'adb' && home != null) ...[
      '$home/Library/Application Support/AnyDeck/tools/platform-tools/adb',
      '$home/Library/Application Support/com.example.adbManage/tools/platform-tools/adb',
      '$home/.local/share/AnyDeck/tools/platform-tools/adb',
      '$home/Library/Caches/AnyDeck/tools/platform-tools/adb',
    ],
    if (toolName == 'adb' && sdkRoot != null) '$sdkRoot/platform-tools/adb',
    if (toolName == 'adb' && home != null)
      '$home/Library/Android/sdk/platform-tools/adb',
    if (toolName == 'emulator' && sdkRoot != null) ...[
      '$sdkRoot/emulator/emulator',
      '$sdkRoot/emulator/emulator.exe',
    ],
    if (toolName == 'emulator' && home != null) ...[
      '$home/Library/Android/sdk/emulator/emulator',
      '$home/AppData/Local/Android/Sdk/emulator/emulator.exe',
    ],
    if (toolName == 'avdmanager' && sdkRoot != null) ...[
      '$sdkRoot/cmdline-tools/latest/bin/avdmanager',
      '$sdkRoot/tools/bin/avdmanager',
    ],
    if (toolName == 'avdmanager' && home != null) ...[
      '$home/Library/Android/sdk/cmdline-tools/latest/bin/avdmanager',
      '$home/Library/Android/sdk/tools/bin/avdmanager',
      '$home/AppData/Local/Android/Sdk/cmdline-tools/latest/bin/avdmanager.bat',
      '$home/AppData/Local/Android/Sdk/tools/bin/avdmanager.bat',
    ],
    if (toolName == 'scrcpy') '/opt/homebrew/bin/scrcpy',
    if (toolName == 'scrcpy') '/usr/local/bin/scrcpy',
    if (toolName == 'go-ios' || toolName == 'ios') ...[
      '/opt/homebrew/bin/ios',
      '/usr/local/bin/ios',
      '/opt/homebrew/bin/go-ios',
      '/usr/local/bin/go-ios',
      if (home != null) ...[
        '$home/go/bin/ios',
        '$home/go/bin/go-ios',
        '$home/Library/Application Support/AnyDeck/tools/ios/ios',
      ],
    ],
    if (toolName == 'hdc') ...[
      if (Platform.environment['HUAWEI_SDK_HOME'] != null)
        '${Platform.environment['HUAWEI_SDK_HOME']}/openharmony/toolchains/hdc',
      if (Platform.environment['OHOS_SDK_HOME'] != null)
        '${Platform.environment['OHOS_SDK_HOME']}/openharmony/toolchains/hdc',
      if (home != null) ...[
        '$home/Library/Huawei/Sdk/openharmony/toolchains/hdc',
        '$home/AppData/Local/Huawei/Sdk/openharmony/toolchains/hdc',
        '$home/AppData/Local/Huawei/Sdk/openharmony/toolchains/hdc.exe',
        '$home/Library/Application Support/AnyDeck/tools/harmony/hdc',
      ],
      '/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains/hdc',
      '/Applications/DevEco-Studio.app/Contents/tools/hdc',
    ],
    '/opt/homebrew/bin/$toolName',
    '/usr/local/bin/$toolName',
    '/usr/bin/$toolName',
  ];

  for (final path in candidates) {
    if (File(path).existsSync()) {
      return path;
    }
  }
  // PATH 中的绝对路径同时供命令执行、目录与终端入口使用。
  if (Platform.isWindows && _toolKey(toolName) == 'ios') {
    return resolveToolFromPath('ios') ?? resolveToolFromPath('go-ios') ?? toolName;
  }
  return resolveToolFromPath(toolName) ?? toolName;
}

Future<String>? _pendingHdcLookup;

/// macOS 图形应用缺少终端 PATH 时，向用户的交互登录 Shell 查询 HDC。
/// 只缓存成功解析的路径，让设备服务复用，也允许安装后重新检测。
Future<String> resolveHarmonyToolPath() {
  final current = resolveToolPath('hdc');
  if (!Platform.isMacOS || current != 'hdc' || hasUserToolPath('hdc')) {
    return Future.value(current);
  }
  return _pendingHdcLookup ??= _lookupShellHdc().whenComplete(() {
    _pendingHdcLookup = null;
  });
}

Future<String> _lookupShellHdc() async {
  final shell = Platform.environment['SHELL'] ?? '/bin/zsh';
  if (['/bin/zsh', '/bin/bash', '/bin/sh'].contains(shell)) {
    final path = await findHdcInShell(shell);
    if (path != null) registerCustomToolPath('hdc', path);
  }
  return resolveToolPath('hdc');
}

/// 仅接受 Shell 成功返回且可执行的 HDC 绝对路径。
Future<String?> findHdcInShell(String shell) async {
  try {
    final result = await runBoundedProcess(shell, ['-ilc', 'command -v hdc']);
    final path = result.stdout.toString().trimRight().split('\n').last;
    if (result.exitCode == 0 &&
        path.startsWith('/') &&
        File(path).existsSync() &&
        canExecutePosixFile(path)) {
      return path;
    }
  } on Exception {
    // Shell 配置异常或查询超时，由原有版本探测返回诊断结果。
  }
  return null;
}

/// 不启动 shell，按宿主 PATH / PATHEXT 定位可执行文件。
String? resolveToolFromPath(String toolName, {String? searchPath}) {
  final extensions = Platform.isWindows
      ? [
          '',
          ...(Platform.environment['PATHEXT'] ?? '.EXE;.COM;.BAT;.CMD').split(
            ';',
          ),
        ]
      : [''];
  for (final entry in (searchPath ?? Platform.environment['PATH'] ?? '').split(
    Platform.isWindows ? ';' : ':',
  )) {
    if (entry.isEmpty) continue;
    final directory = entry.replaceAll(RegExp(r'^"|"$'), '');
    for (final extension in extensions) {
      final file = File(
        '$directory${Platform.pathSeparator}$toolName$extension',
      );
      final stat = file.statSync();
      if (stat.type == FileSystemEntityType.file &&
          (Platform.isWindows || canExecutePosixFile(file.path))) {
        return file.absolute.path;
      }
    }
  }
  return null;
}
