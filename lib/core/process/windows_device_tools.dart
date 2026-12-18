// Windows 设备工具和 DevEco Studio 的常见安装目录，允许路径包含中文与空格。
import 'dart:io';

Iterable<String> windowsStudioRoots(Map<String, String> env) sync* {
  final custom = env['DEVECO_STUDIO_HOME'];
  if (custom != null && custom.isNotEmpty) yield custom;
  for (final base in {
    env['ProgramFiles'],
    env['ProgramW6432'],
    env['LOCALAPPDATA'],
  }) {
    if (base == null || base.isEmpty) continue;
    yield '$base/Huawei/DevEco Studio';
    yield '$base/Huawei/DevEco-Studio';
    yield '$base/Programs/Huawei/DevEco Studio';
  }
}

Iterable<String> windowsDeviceTools(
  String tool,
  Map<String, String> env,
) sync* {
  if (tool != 'ios' && tool != 'hdc') return;
  final ios = tool == 'ios';
  for (final key in ios ? ['GO_IOS_PATH', 'IOS_PATH'] : ['HDC_PATH']) {
    final value = env[key];
    if (value != null &&
        File(value).isAbsolute &&
        value.toLowerCase().endsWith('.exe')) {
      yield value;
    }
  }
  if (ios) {
    for (final root in {
      env['GOBIN'],
      if (env['GOPATH'] case final path? when path.isNotEmpty) '$path/bin',
      if (env['USERPROFILE'] case final path? when path.isNotEmpty)
        '$path/go/bin',
    }) {
      if (root == null || root.isEmpty) continue;
      yield '$root/ios.exe';
      yield '$root/go-ios.exe';
    }
  } else {
    for (final root in {
      env['OHOS_SDK_HOME'],
      env['HUAWEI_SDK_HOME'],
      if (env['LOCALAPPDATA'] case final path? when path.isNotEmpty)
        '$path/Huawei/Sdk',
      for (final path in windowsStudioRoots(env)) '$path/sdk/default',
    }) {
      if (root == null || root.isEmpty) continue;
      yield '$root/toolchains/hdc.exe';
      yield '$root/openharmony/toolchains/hdc.exe';
    }
  }
}
