import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/app_providers.dart';
import '../scrcpy/embedded_scrcpy_service.dart';
import '../scrcpy/screen_record_provider.dart';
import 'foldable_screen_channel.dart';
import 'foldable_screen_models.dart';
import 'foldable_screen_service.dart';

export 'foldable_screen_models.dart';
export 'foldable_screen_session.dart' show FoldableScreenError;

/// 自动模式与当前屏幕分开保存；瞬时失败保留上一次确认的图标供重试。
class FoldableScreenUiState {
  const FoldableScreenUiState({
    this.snapshot,
    this.isBusy = false,
    this.error,
    this.mode = FoldableScreenMode.automatic,
  });

  final FoldableScreenSnapshot? snapshot;
  final bool isBusy;
  final FoldableScreenError? error;
  final FoldableScreenMode mode;
}

/// 同一窗口按连接复用服务；设备侧文件锁负责跨 Isolate、跨 transport 排他。
final foldableScreenServiceProvider = Provider.autoDispose
    .family<FoldableScreenService, String>((ref, deviceId) {
      final service = FoldableScreenService(
        ref.watch(adbServiceProvider),
        deviceId,
      );
      ref.onDispose(() => unawaited(service.dispose()));
      return service;
    });

/// 仅支持设备开启低频状态查询，避免为普通手机常驻 ADB 轮询。
class FoldableScreenController extends Notifier<FoldableScreenUiState> {
  FoldableScreenController(this.deviceId, {this._control = false});

  final String deviceId;
  final bool _control;
  late FoldableScreenService _service;
  FoldableScreenChannel? _channel;
  Timer? _peerTimeout;
  Timer? _timer;
  int _generation = 0;
  Future<void>? _refreshing;

  @override
  FoldableScreenUiState build() {
    _service = ref.watch(foldableScreenServiceProvider(deviceId));
    ref.onDispose(_detach);
    if (_control) {
      // 控制页在 IndexedStack 中保留。隐藏时暂停查询，保留手动选择供其他工具使用。
      ref.listen(selectedToolTabProvider, (_, next) {
        if (next == 1) {
          unawaited(_resume());
        } else {
          _stopPolling();
        }
      });
    } else {
      ref.listen<int?>(activeEmbeddedMirrorProvider(deviceId), (
        previous,
        next,
      ) {
        if (previous != null && next == null) {
          _detach();
          unawaited(_service.release().catchError((Object _) {}));
          state = const FoldableScreenUiState();
        } else if (previous == null && next != null) {
          unawaited(_resume());
        }
      });
    }
    Future.microtask(() {
      if (ref.mounted && (!_control || _canPoll)) unawaited(refresh());
    });
    return const FoldableScreenUiState();
  }

  /// 断开窗口协作，令旧连接的在途回读失效。设备请求由服务单独释放。
  void _detach() {
    ++_generation;
    _stopPolling();
    _peerTimeout?.cancel();
    _peerTimeout = null;
    _channel?.dispose();
    _channel = null;
  }

  FoldableScreenMode _mode(FoldableScreenSnapshot? snapshot) {
    if (snapshot?.hasOverride != true || !_service.ownsOverride) {
      return FoldableScreenMode.automatic;
    }
    return snapshot!.currentScreen == FoldableScreen.inner
        ? FoldableScreenMode.inner
        : FoldableScreenMode.outer;
  }

  bool get _connected => _control
      ? ref.read(deviceOnlineProvider(deviceId))
      : ref.read(activeEmbeddedMirrorProvider(deviceId)) != null;

  bool get _canPoll =>
      _connected && (!_control || ref.read(selectedToolTabProvider) == 1);

  Future<void> _resume() async {
    await _refreshing;
    if (ref.mounted && _canPoll) await refresh();
  }

  Future<void> refresh() {
    if (!ref.mounted || state.isBusy) return Future.value();
    return _refreshing ??= _refresh().whenComplete(() => _refreshing = null);
  }

  Future<void> _refresh() async {
    final generation = _generation;
    try {
      final snapshot = await _service.refresh();
      if (!ref.mounted || generation != _generation) return;
      state = FoldableScreenUiState(snapshot: snapshot, mode: _mode(snapshot));
      if (snapshot != null && _connected) {
        _channel ??= FoldableScreenChannel(deviceId)
          ..listen(onChange: _onPeerChange, onFinished: _onPeerFinished);
        if (_canPoll) _schedulePolling();
      } else {
        _stopPolling();
      }
    } catch (error) {
      if (ref.mounted && generation == _generation) {
        state = FoldableScreenUiState(
          snapshot: state.snapshot,
          mode: state.mode,
          error: _error(error),
        );
        if (_canPoll) _schedulePolling();
      }
    }
  }

  void _schedulePolling() {
    _timer ??= Timer.periodic(
      const Duration(seconds: 3),
      (_) => unawaited(refresh()),
    );
  }

  void _stopPolling() {
    _timer?.cancel();
    _timer = null;
  }

  FoldableScreenError? _guard() {
    if (!_connected) return FoldableScreenError.unavailable;
    if (ref.read(screenPowerOffProvider(deviceId))) {
      return FoldableScreenError.screenOff;
    }
    final record = ref.read(screenRecordProvider(deviceId));
    if (record.isRecording || record.isStarting || record.isStopping) {
      return FoldableScreenError.recording;
    }
    return null;
  }

  Future<FoldableScreenError?> toggle() => _change(automatic: false);
  Future<FoldableScreenError?> restoreAutomatic() => _change(automatic: true);

  /// 已有 Helper 优先；都未启动时交给整机投屏，沿用其停止与换线清理。
  Future<bool> _onPeerChange(bool automatic, bool peerHasSession) async {
    if (!ref.mounted || state.isBusy) throw FoldableScreenError.unavailable;
    final blocked = _guard();
    if (blocked != null) throw blocked;
    if (_service.hasSession || (!_control && !peerHasSession)) {
      final error = await _change(automatic: automatic, forwarded: true);
      if (error != null) throw error;
      return true;
    }
    // 对方本地执行时同步禁用录屏和息屏。窗口异常退出时也能自行恢复。
    ++_generation;
    state = FoldableScreenUiState(
      snapshot: state.snapshot,
      mode: state.mode,
      isBusy: true,
    );
    _peerTimeout = Timer(const Duration(seconds: 30), _onPeerFinished);
    return false;
  }

  void _onPeerFinished() {
    if (!ref.mounted || _peerTimeout == null) return;
    _peerTimeout?.cancel();
    _peerTimeout = null;
    state = FoldableScreenUiState(snapshot: state.snapshot, mode: state.mode);
    unawaited(_resume());
  }

  Future<FoldableScreenError?> _change({
    required bool automatic,
    bool forwarded = false,
  }) async {
    if (!ref.mounted || state.isBusy) return null;
    final blocked = _guard();
    if (blocked != null) return blocked;
    final generation = ++_generation;
    state = FoldableScreenUiState(
      snapshot: state.snapshot,
      mode: state.mode,
      isBusy: true,
    );
    final channel = forwarded ? null : _channel;
    var local = false;
    try {
      final handled =
          channel != null &&
          await channel.tryChange(
            automatic: automatic,
            hasSession: _service.hasSession,
          );
      local = !handled;
      if (!ref.mounted || generation != _generation) return null;
      // 点击时重新确认实际主屏，防止刚好手动折叠手机后反向选择错误。
      final current = await _service.refresh();
      if (!ref.mounted || generation != _generation) return null;
      if (current?.currentScreen == null) throw FoldableScreenError.unavailable;
      if (handled) {
        state = FoldableScreenUiState(snapshot: current, mode: _mode(current));
        return null;
      }
      state = FoldableScreenUiState(
        snapshot: current,
        mode: _mode(current),
        isBusy: true,
      );
      final snapshot = automatic
          ? await _service.restoreAutomatic()
          : await _service.select(
              current!.currentScreen == FoldableScreen.inner
                  ? FoldableScreen.outer
                  : FoldableScreen.inner,
            );
      if (ref.mounted && generation == _generation) {
        state = FoldableScreenUiState(
          snapshot: snapshot,
          mode: _mode(snapshot),
        );
      }
      return null;
    } catch (error) {
      final failure = _error(error);
      if (ref.mounted && generation == _generation) {
        var snapshot = state.snapshot;
        if (failure == FoldableScreenError.unsupported) {
          snapshot = null;
          _stopPolling();
        } else {
          // 请求失败后的设备侧回滚可能改变了实际屏幕，不能继续显示旧的手动图标。
          try {
            snapshot = await _service.refresh(readDisplay: true);
          } catch (_) {}
        }
        if (!ref.mounted || generation != _generation) return failure;
        state = FoldableScreenUiState(
          snapshot: snapshot,
          mode: _mode(snapshot),
          error: failure,
        );
      }
      return failure;
    } finally {
      if (local && channel != null) unawaited(channel.finished());
      if (ref.mounted && state.snapshot != null && _canPoll) _schedulePolling();
    }
  }

  FoldableScreenError _error(Object error) => error is FoldableScreenError
      ? error
      : error is TimeoutException
      ? FoldableScreenError.timeout
      : FoldableScreenError.failed;
}

final foldableScreenProvider = NotifierProvider.autoDispose
    .family<FoldableScreenController, FoldableScreenUiState, String>(
      FoldableScreenController.new,
    );

/// 控制页以当前 ADB 连接为生命周期，无需本窗口启动 scrcpy。
final controlFoldableScreenProvider = NotifierProvider.autoDispose
    .family<FoldableScreenController, FoldableScreenUiState, String>(
      (deviceId) => FoldableScreenController(deviceId, control: true),
    );
