// macOS 安装器与 HAL 探测。安装包只从当前 App 的 Resources 目录打开。
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../scrcpy/rust_device_bridge.dart';

enum MicDriver { unavailable, missing, restart, ready }

const _bundle = '/Library/Audio/Plug-Ins/HAL/AnyDeckMicrophone.driver';
String get _installer =>
    '${File(Platform.resolvedExecutable).parent.parent.path}/Resources/AnyDeckMicrophone.pkg';

/// 首次连接 Core Audio 可能阻塞，将查询移出 UI Isolate。
final micDriverProvider = FutureProvider.autoDispose<MicDriver>((ref) async {
  if (!Platform.isMacOS) return MicDriver.unavailable;
  if (!await Directory(_bundle).exists()) {
    return await File(_installer).exists()
        ? MicDriver.missing
        : MicDriver.unavailable;
  }
  return Isolate.run(() {
    final lookup = RustDeviceBridge.instance.library
        .lookupFunction<Uint32 Function(), int Function()>(
          'anydeck_microphone_device',
        );
    return lookup() == 0 ? MicDriver.restart : MicDriver.ready;
  });
});

/// 卸载时仅在 Finder 定位本插件，删除与管理员授权均由系统处理。
Future<bool> openMicDriver(bool installed) async {
  try {
    final result = await Process.run('/usr/bin/open', [
      if (installed) '-R',
      installed ? _bundle : _installer,
    ]).timeout(const Duration(seconds: 10));
    return result.exitCode == 0;
  } catch (_) {
    return false;
  }
}
