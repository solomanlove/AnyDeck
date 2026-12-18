import 'dart:async';

import 'package:flutter/foundation.dart';

import '../harmony/hdc_service.dart';
import '../ios/ios_command_service.dart';
import '../ios/ios_device_service.dart';
import 'adb_result.dart';
import 'adb_track_session.dart';
import 'discovered_device.dart';
import 'adb_service.dart';

/// 主窗口常驻的设备发现聚合器，汇总 ADB、HDC 与 iOS 设备。
/// ADB 使用 `host:track-devices-l` 监听，HDC 与 iOS 定时检测并支持主动刷新。
/// 隐藏窗口、最小化、切换 Tab 均保持持续监听，退出应用时释放。
class DeviceDiscoveryTracker {
  DeviceDiscoveryTracker({
    required this._adbService,
    this._iosDeviceService,
    this._hdcService,
    this.isSubWindow = false,
    this.createSession = AdbTrackSession.new,
  }) {
    if (!isSubWindow) {
      _startTracking();
    }
  }

  final AdbService _adbService;
  final IosDeviceService? _iosDeviceService;
  final HdcService? _hdcService;
  final bool isSubWindow;

  final _streamController =
      StreamController<List<DiscoveredDevice>>.broadcast();

  final AdbTrackSession Function() createSession;
  AdbTrackSession? _session;
  Timer? _stable;
  bool _background = false;
  int _failures = 0;
  int restarts = 0;
  int frames = 0;
  bool tracking = false;
  int retrySeconds = 0;
  String? lastError;
  bool _running = false;
  bool _refreshPending = false;
  Timer? _reconnectTimer;
  Timer? _iosPollTimer;
  Timer? _harmonyPollTimer;
  Future<List<DiscoveredDevice>>? _harmonyRefresh;
  Future<void>? _iosRefresh;
  bool _restartingIos = false;
  bool _isDisposed = false;

  List<DiscoveredDevice> _androidDevices = [];
  List<DiscoveredDevice> _iosDevices = [];
  List<DiscoveredDevice> _harmonyDevices = [];
  List<DiscoveredDevice> _lastPublished = [];

  Stream<List<DiscoveredDevice>> get deviceStream => _streamController.stream;

  List<DiscoveredDevice> get currentDevices => _lastPublished;

  Future<void> _startTracking() async {
    if (_isDisposed || isSubWindow) return;

    // HDC 独立启动，避免 ADB/iOS 初始化失败或慢查询阻塞鸿蒙设备发现。
    _startHarmonyPolling();

    unawaited(_track());
    await refreshIosDevices();
    _startIosPolling();
  }

  /// 唤醒和网络切换时合并刷新，始终等旧会话结束后再启动。
  void recover() {
    if (_isDisposed || isSubWindow) return;
    _reconnectTimer?.cancel();
    if (_running) {
      _refreshPending = true;
      _session?.close();
    } else {
      unawaited(_track());
    }
  }

  Future<void> _track() async {
    if (_running || _isDisposed) return;
    _running = true;
    retrySeconds = 0;
    try {
      // CLI 只负责启动服务和初始快照，兼容自定义工具路径。
      final initial = await _adbService.listDevices();
      if (_isDisposed || _refreshPending) return;
      _androidDevices = initial;
      _publish();
      final session = _session = createSession();
      await session.listen((payload) {
        if (_isDisposed || _refreshPending) return;
        tracking = true;
        frames++;
        lastError = null;
        _stable ??= Timer(const Duration(seconds: 30), () => _failures = 0);
        _androidDevices = List.unmodifiable(payload.split('\n')
            .map((line) => _adbService.parseDeviceLine(line.trim()))
            .whereType<DiscoveredDevice>());
        _publish();
      });
    } on AdbToolMissing {
      // 安装前不连接空会话，保留 finally 的退避探测，工具就绪后自动恢复。
      if (!_isDisposed && !_refreshPending) {
        _androidDevices = [];
        lastError = null;
        _publish();
      }
    } catch (error) {
      if (!_isDisposed && !_refreshPending) {
        lastError = error.runtimeType.toString();
        debugPrint('[DeviceDiscoveryTracker] $lastError');
      }
    } finally {
      _session?.close();
      _session = null;
      _stable?.cancel();
      _stable = null;
      tracking = false;
      _running = false;
      if (!_isDisposed) {
        if (_refreshPending) {
          _refreshPending = false;
          unawaited(_track());
        } else {
          const delays = [2, 4, 8, 16, 32, 60];
          retrySeconds = delays[_failures];
          if (_failures < delays.length - 1) _failures++;
          _reconnectTimer = Timer(Duration(seconds: retrySeconds), () {
            restarts++;
            unawaited(_track());
          });
        }
      }
    }
  }

  /// 后台无对应设备时降低辅助平台检测频率，ADB 保持事件驱动。
  void setBackground(bool value) {
    if (_background == value || isSubWindow || _isDisposed) return;
    _background = value;
    _startIosPolling();
    _startHarmonyPolling();
    if (!value) unawaited(refreshIosDevices());
  }

  void _startIosPolling() {
    _iosPollTimer?.cancel();
    if (_isDisposed || isSubWindow || _restartingIos || _iosDeviceService == null) {
      return;
    }
    _iosPollTimer = Timer(Duration(seconds: _background && _iosDevices.isEmpty ? 30 : 5), () async {
      await refreshIosDevices();
      _startIosPolling();
    });
  }

  /// iOS 发现请求串行化；慢查询期间到来的定时 tick 直接跳过。
  Future<void> refreshIosDevices() async {
    if (_iosRefresh != null || _restartingIos || _isDisposed) return;
    await _pollIosDevices();
    _publish();
  }

  Future<void> _pollIosDevices() {
    if (_restartingIos || _isDisposed) return Future.value();
    return _iosRefresh ??= _queryIosDevices().whenComplete(
      () => _iosRefresh = null,
    );
  }

  Future<void> _queryIosDevices() async {
    try {
      if (_iosDeviceService != null) {
        final devices = await _iosDeviceService.listDevices();
        if (!_isDisposed && !_restartingIos) _iosDevices = devices;
      }
    } catch (e) {
      debugPrint('[DeviceDiscoveryTracker] iOS poll error: $e');
    }
  }

  /// 重启 AnyDeck 持有的 iOS 发现服务，不终止外部 tunnel、WDA 或投屏进程。
  /// 先等待旧查询结束，再用当前配置的 go-ios 验证新连接，失败时保留旧列表。
  Future<AdbResult> restartIosDiscovery(IosCommandService commands) async {
    if (_isDisposed || isSubWindow || _iosDeviceService == null || _restartingIos) {
      throw StateError('iOS discovery unavailable');
    }
    _restartingIos = true;
    _iosPollTimer?.cancel();
    try {
      await _iosRefresh?.timeout(const Duration(seconds: 15));
      if (_isDisposed) throw StateError('iOS discovery disposed');
      final result = await commands.run(
        ['list', '--details'],
        timeout: const Duration(seconds: 10),
      );
      if (result.isSuccess && !_isDisposed) {
        _iosDevices = IosDeviceService.parseDeviceListOutput(
          result.stdout,
          requireList: true,
        );
        _publish();
      }
      return result;
    } finally {
      _restartingIos = false;
      _startIosPolling();
    }
  }

  /// HDC 没有事件流，前台每 2 秒检测，后台无设备时降频。
  void _startHarmonyPolling() {
    if (_isDisposed || isSubWindow || _hdcService == null) return;
    _harmonyPollTimer?.cancel();
    if (!_background) unawaited(refreshHarmonyDevices());
    _scheduleHarmony();
  }

  void _scheduleHarmony() {
    if (_isDisposed) return;
    _harmonyPollTimer?.cancel();
    _harmonyPollTimer = Timer(Duration(seconds: _background && _harmonyDevices.isEmpty ? 30 : 2), () {
      unawaited(refreshHarmonyDevices());
      _scheduleHarmony();
    });
  }

  /// 自动检测和手动刷新共用在途请求，避免慢查询堆积及旧结果覆盖新结果。
  Future<List<DiscoveredDevice>> refreshHarmonyDevices({bool publish = true}) async {
    if (_isDisposed) return _harmonyDevices;
    final refresh = _harmonyRefresh ??= _pollHarmonyDevices();
    try {
      final devices = await refresh;
      if (publish) _publish();
      return devices;
    } finally {
      if (identical(_harmonyRefresh, refresh)) _harmonyRefresh = null;
    }
  }

  Future<List<DiscoveredDevice>> _pollHarmonyDevices() async {
    try {
      if (_hdcService != null) {
        final devices = await _hdcService.listDevices();
        // 退出后迟到的结果不能再修改快照或向已关闭的 Stream 发布。
        if (!_isDisposed) _harmonyDevices = devices;
      }
    } catch (e) {
      debugPrint('[DeviceDiscoveryTracker] HarmonyOS refresh error: $e');
    }
    return _harmonyDevices;
  }

  void _publish() {
    if (_isDisposed) return;
    final all = [..._androidDevices, ..._iosDevices, ..._harmonyDevices];
    if (!_sameDeviceList(_lastPublished, all)) {
      _lastPublished = all;
      _streamController.add(all);
    }
  }

  bool _sameDeviceList(List<DiscoveredDevice> a, List<DiscoveredDevice> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      // 快速重连可能始终显示在线，仍须发布新 transport，避免共享绑定读取旧快照。
      if (a[i].id != b[i].id ||
          a[i].status != b[i].status ||
          a[i].model != b[i].model ||
          a[i].transportId != b[i].transportId ||
          // 同一 UDID 切换 USB 与 Wi-Fi 时，注册表需要立即更新离线策略。
          !setEquals(a[i].iosConnectionTypes, b[i].iosConnectionTypes) ||
          a[i].product != b[i].product) {
        return false;
      }
    }
    return true;
  }

  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _reconnectTimer?.cancel();
    _iosPollTimer?.cancel();
    _harmonyPollTimer?.cancel();
    _stable?.cancel();
    _session?.close();
    tracking = false;
    retrySeconds = 0;
    _streamController.close();
  }
}
