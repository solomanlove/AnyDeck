// 分别核对内嵌版本、系统文件和 Core Audio 实际加载状态。
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../process/bounded_process.dart';
import '../scrcpy/rust_device_bridge.dart';
import 'microphone_installer.dart';

enum MicDriver { unavailable, missing, update, restart, ready }

Future<int> _version(String bundle) async {
  final result = await runBoundedProcess('/usr/bin/plutil', [
    '-extract',
    'CFBundleVersion',
    'raw',
    '-o',
    '-',
    '$bundle/Contents/Info.plist',
  ]);
  if (result.exitCode != 0) throw const FormatException();
  return int.parse(result.stdout.toString().trim());
}

/// 旧版本需要更新，不能仅凭设备 UID 判断新驱动已安装。
final micDriverProvider = FutureProvider.autoDispose<MicDriver>((ref) async {
  // Windows 的未签名开发制品不内嵌，仅探测已可打开的 AnyDeck 采集端。
  if (Platform.isWindows) {
    return Isolate.run(() {
      final lookup = RustDeviceBridge.instance.library
          .lookupFunction<Uint32 Function(), int Function()>(
            'anydeck_microphone_device',
          );
      return lookup() == 0 ? MicDriver.unavailable : MicDriver.ready;
    });
  }
  if (!Platform.isMacOS) return MicDriver.unavailable;
  final bundled = await Directory(embeddedMic).exists();
  if (!await Directory(installedMic).exists()) {
    return bundled ? MicDriver.missing : MicDriver.unavailable;
  }
  if (bundled && await _version(embeddedMic) > await _version(installedMic)) {
    return MicDriver.update;
  }
  return Isolate.run(() {
    final lookup = RustDeviceBridge.instance.library
        .lookupFunction<Uint32 Function(), int Function()>(
          'anydeck_microphone_device',
        );
    return lookup() == 0 ? MicDriver.restart : MicDriver.ready;
  });
});

final micInstallerProvider = Provider((ref) => manageMicDriver);

typedef MicOperation = ({bool busy, String? message});

final micOperationProvider = NotifierProvider<MicOperations, MicOperation>(
  MicOperations.new,
);

/// 授权期间离开设置仍保留互斥状态。操作结束统一回读，禁止把授权成功当作设备就绪。
class MicOperations extends Notifier<MicOperation> {
  @override
  MicOperation build() => (busy: false, message: null);

  void refresh() {
    if (state.busy) return;
    state = (busy: false, message: null);
    ref.invalidate(micDriverProvider);
  }

  Future<void> run(MicAction action) async {
    if (state.busy) return;
    state = (busy: true, message: 'micWorking');
    var result = MicResult.failed;
    try {
      result = await ref.read(micInstallerProvider)(action);
    } catch (_) {
      // 工具不可用、无权限或等待授权超时，均可在设置中重试。
    }
    if (!ref.mounted) return;
    ref.invalidate(micDriverProvider);
    state = (
      busy: false,
      message: switch (result) {
        MicResult.cancelled => 'micCancelled',
        MicResult.failed => 'micDriverFailed',
        MicResult.done when action == MicAction.uninstall => 'micRemoved',
        MicResult.done => null,
      },
    );
  }
}
