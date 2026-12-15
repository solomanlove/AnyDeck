// 主窗口持有唯一的麦克风共享会话。切页保留，断线和退出释放，不持久化开启状态。
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/app_providers.dart';
import '../scrcpy/auxiliary_backend.dart';
import '../scrcpy/device_capture_compatibility.dart';
import '../scrcpy/embedded_scrcpy_service.dart';
import '../scrcpy/rust_device_session.dart';
import 'microphone_driver.dart';

final sharedMicFactoryProvider = Provider<AuxiliaryBackend Function(String)>((
  ref,
) {
  final adb = ref.watch(adbServiceProvider);
  final service = ref.watch(embeddedScrcpyServiceProvider);
  return (id) => RustAuxiliaryBackend(
    RustDeviceSession(
      adb: adb.executable,
      deviceId: id,
      resolveJar: service.extractScrcpyServerJar,
      kind: 6,
    ),
  );
});

class MicShare {
  const MicShare({this.id, this.message, this.stopping = false});
  final String? id;
  final String? message;
  final bool stopping;
}

final sharedMicProvider = NotifierProvider<SharedMic, MicShare>(SharedMic.new);

/// 以会话身份拦截迟到的启动和退出事件，避免旧手机影响新共享。
class SharedMic extends Notifier<MicShare> {
  AuxiliaryBackend? _session;
  ProviderSubscription<bool>? _online;

  @override
  MicShare build() {
    ref.onDispose(() {
      final session = _session;
      _session = null;
      session?.cancel();
      unawaited(session?.stop().catchError((Object _) {}));
    });
    return const MicShare();
  }

  Future<void> start(String id) async {
    if (state.id != null ||
        ref.read(micOperationProvider).busy ||
        !ref.read(captureHostSupportedProvider) ||
        !ref.read(deviceOnlineProvider(id)) ||
        (ref.read(captureSdkProvider(id)).value ?? 0) < 30 ||
        ref.read(micDriverProvider).value != MicDriver.ready) {
      return;
    }
    final starting = MicShare(id: id, message: 'auxStarting');
    state = starting;
    try {
      final session = _session = ref.read(sharedMicFactoryProvider)(id);
      _online = ref.listen(deviceOnlineProvider(id), (_, online) {
        if (!online) unawaited(stop('auxDisconnected'));
      });
      await session.start();
      if (!ref.mounted || _session != session) return;
      state = MicShare(id: id);
      unawaited(_watch(session));
    } catch (_) {
      if (ref.mounted && identical(state, starting)) {
        await stop('micShareFailed');
      }
    }
  }

  Future<void> _watch(AuxiliaryBackend session) async {
    try {
      await session.exited;
    } catch (_) {
      // 异常退出与断线都结束共享，禁止自动改用其他手机。
    }
    if (ref.mounted && _session == session) await stop('micShareFailed');
  }

  Future<void> stop([String? message]) async {
    if (state.id == null || state.stopping) return;
    final session = _session;
    _session = null;
    _online?.close();
    _online = null;
    state = MicShare(id: state.id, message: 'auxStopping', stopping: true);
    try {
      session?.cancel();
      await session?.stop();
    } catch (_) {
      message = 'auxStopFailed';
    }
    if (ref.mounted) state = MicShare(message: message);
  }
}
