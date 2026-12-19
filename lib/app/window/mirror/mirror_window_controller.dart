import 'dart:async';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';
import 'package:file_selector/file_selector.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../l10n/app_localizations.dart';
import '../../settings/app_settings_controller.dart';
import '../../../core/adb/adb_result.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/apps/adb_package.dart';
import '../../../core/providers/transfer_provider.dart';
import '../../../core/scrcpy/embedded_scrcpy_service.dart';
import '../../../core/scrcpy/fusion_display_resize.dart';
import '../../widget/app_toast.dart';
import 'mirror_aspect_resolver.dart';
import 'mirror_audio_focus_coordinator.dart';
import 'app_mirror_launch_coordinator.dart';
import 'mirror_window_frame_adapter.dart';
import '../multi_window_compat.dart';
import '../sub_window_method_dispatcher.dart';
import '../../../core/ios/ios_mirror_service.dart';
import '../../../core/harmony/harmony_mirror_service.dart';

/// 投屏独立窗口的业务逻辑与状态控制器。
/// 采用 ChangeNotifier 实现，将功能逻辑与 UI 界面彻底剥离。
class MirrorWindowController extends ChangeNotifier {
  static const Size _minimumWindowSize = Size(320, 420);

  final WidgetRef ref;
  final String deviceId;
  final String windowId;
  final String? newDisplay;
  final String? startApp;
  final String? physicalDeviceKey;
  final bool isIos;
  final bool isHarmony;

  MirrorWindowController({
    required this.ref,
    required this.deviceId,
    required this.windowId,
    this.newDisplay,
    this.startApp,
    this.physicalDeviceKey,
    this.isIos = false,
    this.isHarmony = false,
  });

  // ==================== 状态属性 (State Properties) ====================

  /// 投屏加载状态
  bool _isLoading = true;
  bool get isLoading => _isLoading;

  /// 启动投屏失败时的错误消息
  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  /// 窗口是否处于全屏状态
  bool _isFullScreen = false;
  bool get isFullScreen => _isFullScreen;
  bool _isNativeFullScreen = false;
  bool _isNativeMaximized = false;

  /// 窗口是否置顶
  bool _isAlwaysOnTop = false;
  bool get isAlwaysOnTop => _isAlwaysOnTop;
  bool get isAppMirror => startApp != null;

  /// 当前投屏窗口是否因同设备其他窗口占用音频而静音。
  bool _isAudioMuted = false;
  bool get isAudioMuted => _isAudioMuted;
  bool _audioFocusPrepared = false;
  bool _startupRecoveryAttempted = false;
  bool _disposed = false;
  Future<void> Function()? _stopMirror;
  EmbeddedScrcpyService? _androidMirrorService;
  final MirrorAudioFocusCoordinator _audioFocusCoordinator =
      MirrorAudioFocusCoordinator();
  late final Future<dynamic> Function(MethodCall) _audioFocusHandler =
      _handleAudioFocusCall;

  Timer? _identifyTimer;
  String? _currentPackageName;
  AdbPackage? _currentForegroundPackage;
  AdbPackage? get currentForegroundPackage => _currentForegroundPackage;
  bool _isIdentifyingApp = false;

  /// 当已成功获取前台应用 icon 时，返回更友好的应用名称。
  String? foregroundAppNameWithIcon(String packageName) {
    final package = _currentForegroundPackage;
    final iconPath = package?.iconLocalPath;
    final label = package?.label?.trim();
    if (package == null ||
        package.name != packageName ||
        iconPath == null ||
        iconPath.isEmpty ||
        !File(iconPath).existsSync() ||
        label == null ||
        label.isEmpty) {
      return null;
    }
    return label;
  }

  /// 强停前台应用成功后清理标题栏 app icon 状态。
  void clearForegroundAppIfMatches(String packageName) {
    if (_currentPackageName != packageName) {
      return;
    }
    _currentPackageName = null;
    _currentForegroundPackage = null;
    notifyListeners();
  }

  /// 用于获取投屏 Viewer 尺寸的全局 Key
  late final GlobalKey _viewerKey;

  /// 用于 macOS 原生窗口通讯的 MethodChannel
  static const _windowChannel = MethodChannel('any_deck/window');

  Timer? _resizeSettleTimer;
  Timer? _fusionResizeTimer;
  FusionDisplayResizer? _fusionResizer;
  FusionDisplayUpdateQueue? _fusionUpdateQueue;
  Timer? _fusionResizeDeadline;
  FusionDisplayGeometry? _pendingFusionGeometry;
  int _fusionResizeEpoch = 0;
  int? _lastFusionFrameWidth;
  int? _lastFusionFrameHeight;
  bool _fusionDensityApplied = false;
  bool _isFusionResizing = false;
  bool get isFusionResizing => _isFusionResizing;
  Timer? _resizeThrottleTimer;
  Timer? _orientationSettleTimer;
  final MirrorAspectResolver _aspectResolver = MirrorAspectResolver();
  bool _isApplyingWindowAutoFit = false;
  double? _pendingRotationAspect;
  double? _lastVideoAspect;
  bool _isFittingPendingRotation = false;
  // ==================== 初始化与销毁 (Init & Dispose) ====================

  /// 初始化控制器，绑定视图 Key 并启动投屏相关逻辑
  void init(
    GlobalKey viewerKey, {
    bool? initialAlwaysOnTop,
    bool autoStartMirroring = true,
  }) {
    _viewerKey = viewerKey;
    // 缓存停止入口，换线销毁旧内容时不能再通过已卸载 WidgetRef 查找 Provider。
    _stopMirror = isIos
        ? ref.read(activeIosMirrorProvider(deviceId).notifier).forceStop
        : isHarmony
            ? ref.read(activeHarmonyMirrorProvider(deviceId).notifier).forceStop
            : ref.read(activeEmbeddedMirrorProvider(deviceId).notifier).forceStop;
    if (!isIos && !isHarmony) {
      _androidMirrorService = ref.read(embeddedScrcpyServiceProvider);
      SubWindowMethodDispatcher.registerHandler(_audioFocusHandler);
    }
    // 优先从传入的参数（主窗口状态/快照）获取置顶状态，其次从全局配置中读取
    if (initialAlwaysOnTop != null) {
      _isAlwaysOnTop = initialAlwaysOnTop;
    } else {
      _isAlwaysOnTop = ref.read(appSettingsProvider).scrcpyAlwaysOnTop;
      // 异步检查持久化配置以防 _load() 尚未完成
      unawaited(SharedPreferences.getInstance().then((prefs) {
        final saved = prefs.getBool('settings.scrcpyAlwaysOnTop');
        if (saved != null && saved != _isAlwaysOnTop) {
          updateAlwaysOnTop(saved);
        }
      }));
    }

    // 针对 macOS 进行特殊窗口通道事件的绑定
    if (Platform.isMacOS) {
      _windowChannel.setMethodCallHandler((call) async {
        if (call.method == 'onWindowEnterFullScreen') {
          onWindowEnterFullScreen();
        } else if (call.method == 'onWindowLeaveFullScreen') {
          onWindowLeaveFullScreen();
        }
      });
      unawaited(_invokeNativeWindowMethod('initWindow'));
    }

    // 设置初始置顶状态
    unawaited(_setAlwaysOnTop(_isAlwaysOnTop));
    unawaited(windowManager.setMinimumSize(_minimumWindowSize));

    // 异步启动投屏服务（纯 AirPlay 窗口不自动拉起 USB 采集，避免抢占音频路由）
    if (autoStartMirroring) {
      startMirroring();
    } else {
      _isLoading = false;
    }
  }

  /// 释放控制器持有的资源
  void disposeController() {
    _disposed = true;
    if (Platform.isMacOS) {
      _windowChannel.setMethodCallHandler(null);
    }
    _identifyTimer?.cancel();
    _resizeSettleTimer?.cancel();
    _fusionResizeTimer?.cancel();
    _fusionResizeDeadline?.cancel();
    _resizeThrottleTimer?.cancel();
    _orientationSettleTimer?.cancel();
    unawaited(_setWindowAspectRatio(0));
    if (!isIos && !isHarmony) {
      SubWindowMethodDispatcher.removeHandler(_audioFocusHandler);
      _androidMirrorService?.setMuted(deviceId, true);
      if (_audioFocusPrepared) {
        unawaited(
          _audioFocusCoordinator.release(
            currentWindowId: windowId,
            deviceId: deviceId,
            physicalDeviceKey: physicalDeviceKey,
          ),
        );
      }
    }
    forceStopMirroring();
  }

  Future<dynamic> _handleAudioFocusCall(MethodCall call) async {
    if (call.method != MirrorAudioFocusCoordinator.methodName) return null;
    final arguments = call.arguments;
    if (arguments is! Map ||
        (arguments['deviceId'] != deviceId &&
            (physicalDeviceKey == null ||
                arguments['physicalDeviceKey'] != physicalDeviceKey))) {
      return null;
    }

    final muted = arguments['muted'] == true;
    _isAudioMuted = muted;
    ref.read(embeddedScrcpyServiceProvider).setMuted(deviceId, muted);
    notifyListeners();
    return true;
  }

  Future<void> _prepareAudioFocus() async {
    if (isIos || isHarmony || _audioFocusPrepared) return;
    _isAudioMuted = await _audioFocusCoordinator.claim(
      currentWindowId: windowId,
      deviceId: deviceId,
      physicalDeviceKey: physicalDeviceKey,
      isAppMirror: startApp != null,
    );
    _audioFocusPrepared = true;
  }

  /// 强制停止投屏并清理 adb/scrcpy 会话
  Future<void> forceStopMirroring() async {
    _orientationSettleTimer?.cancel();
    _fusionResizeEpoch++;
    _fusionResizeTimer?.cancel();
    _fusionResizeDeadline?.cancel();
    _pendingFusionGeometry = null;
    try {
      if (_stopMirror != null) {
        await _stopMirror!();
        return;
      }
      if (_disposed) return;
      if (isIos) {
        await ref.read(activeIosMirrorProvider(deviceId).notifier).forceStop();
      } else if (isHarmony) {
        await ref.read(activeHarmonyMirrorProvider(deviceId).notifier).forceStop();
      } else {
        await ref.read(activeEmbeddedMirrorProvider(deviceId).notifier).forceStop();
      }
    } catch (e) {
      debugPrint('Failed to force stop mirroring: $e');
    }
  }

  /// 强制重启投屏服务（用于刷新/重新连接）
  Future<void> restartMirroring() async {
    _startupRecoveryAttempted = false;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    await forceStopMirroring();
    await Future.delayed(const Duration(milliseconds: 300));
    await startMirroring();
  }

  /// 开始/重试启动投屏服务
  Future<void> startMirroring() async {
    if (_disposed) return;
    _fusionResizeEpoch++;
    _fusionResizeTimer?.cancel();
    _fusionResizeDeadline?.cancel();
    _fusionResizer = null;
    _fusionUpdateQueue = null;
    _pendingFusionGeometry = null;
    _fusionDensityApplied = false;
    _isFusionResizing = false;
    _lastFusionFrameWidth = null;
    _lastFusionFrameHeight = null;
    _isLoading = true;
    _errorMessage = null;
    _lastVideoAspect = null;
    _orientationSettleTimer?.cancel();
    _pendingRotationAspect = null;
    notifyListeners();

    try {
      await _prepareAudioFocus();
      if (_disposed) return;
      if (isIos) {
        final activeMirror = ref.read(activeIosMirrorProvider(deviceId));
        if (activeMirror == null) {
          await ref.read(activeIosMirrorProvider(deviceId).notifier).toggleMirroring();
        }
      } else if (isHarmony) {
        final activeMirror = ref.read(activeHarmonyMirrorProvider(deviceId));
        if (activeMirror == null) {
          await ref.read(activeHarmonyMirrorProvider(deviceId).notifier).toggleMirroring();
        }
      } else {
        // 检查当前设备是否已经有激活的投屏通道
        final activeMirror = ref.read(activeEmbeddedMirrorProvider(deviceId));
        if (activeMirror == null) {
          // 激活投屏
          await ref
              .read(activeEmbeddedMirrorProvider(deviceId).notifier)
              .toggleMirroring(
                newDisplay: newDisplay,
                startApp: startApp,
                initiallyMuted: _isAudioMuted,
              );
        }
      }
      // Texture 注册成功不代表已有可显示像素；等首帧解码后再撤掉 loading。
      if (!isIos) {
        final deadline = DateTime.now().add(const Duration(seconds: 15));
        while (true) {
          if (_disposed) return;
          final size = isHarmony
              ? ref.read(harmonyMirrorServiceProvider).getVideoSize(deviceId)
              : ref.read(embeddedScrcpyServiceProvider).getVideoSize(deviceId);
          if (size != null && size['width']! > 0 && size['height']! > 0) break;
          if (DateTime.now().isAfter(deadline)) {
            throw StateError('Mirror first video frame timed out');
          }
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      }
      if (isAppMirror && !isHarmony) {
        ref.read(embeddedScrcpyServiceProvider).finishAppLaunchGuard(deviceId);
      }
      _isLoading = false;
      _startupRecoveryAttempted = false;
      notifyListeners();

      if (!isIos) {
        if (!isHarmony) {
          // 初始化识别前台应用
          identifyForegroundApp();
        }

        // 启动时自动适配窗口大小以消除黑边
        if (isAppMirror) {
          _scheduleFusionDisplayResize();
        } else {
          _autoFitWindowOnStart();
        }
      }
    } catch (e) {
      if (_disposed) return;
      if (!isIos &&
          !isHarmony &&
          !_startupRecoveryAttempted &&
          _isRecoverableMirrorStartupError(e)) {
        _startupRecoveryAttempted = true;
        debugPrint('Mirror startup failed transiently, retrying once: $e');
        await ref
            .read(activeEmbeddedMirrorProvider(deviceId).notifier)
            .forceStop();
        // 预留充分的资源释放与 MediaCodec 冷却时间，避免在荣耀Play3等芯片上重试立即碰撞
        await Future<void>.delayed(const Duration(milliseconds: 800));
        await startMirroring();
        return;
      }
      _isLoading = false;
      if (!isIos && !isHarmony) {
        await forceStopMirroring();
        if (_audioFocusPrepared) {
          _audioFocusPrepared = false;
          await _audioFocusCoordinator.release(
            currentWindowId: windowId,
            deviceId: deviceId,
            physicalDeviceKey: physicalDeviceKey,
          );
        }
      }
      var msg = e.toString();
      if (msg.startsWith('Exception: ')) {
        msg = msg.substring('Exception: '.length);
      }
      _errorMessage = msg;
      notifyListeners();
    }
  }

  /// 换线会重建窗口内容，旧异步任务完成时不再通知已释放的视图。
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  bool _isRecoverableMirrorStartupError(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('rust mirror session failed to connect') ||
        message.contains('rust mirror session connection timed out') ||
        message.contains('mirror first video frame timed out');
  }

  /// 切换窗口全屏状态
  void toggleFullScreen(BuildContext context, bool fullscreen) async {
    _isFullScreen = fullscreen;
    if (fullscreen) {
      unawaited(_setWindowAspectRatio(0));
    } else if (!isAppMirror) {
      unawaited(_fitWindowToCurrentAspect());
    }
    notifyListeners();

    var handled = false;
    if (Platform.isMacOS) {
      handled = await _invokeNativeWindowMethod('setFullScreen', fullscreen);
    }
    if (!handled) {
      try {
        await windowManager.setFullScreen(fullscreen);
      } catch (e) {
        debugPrint('Failed to set fullscreen: $e');
      }
    }
    if (isAppMirror) _scheduleFusionDisplayResize();

    // 仅在进入全屏时弹出提示信息
    if (fullscreen && context.mounted) {
      AppToast.show(context, '已进入全屏，按 ESC 或双击屏幕可退出全屏');
    }
  }

  /// 外部窗口管理器通知：进入全屏
  void onWindowEnterFullScreen() {
    _isNativeFullScreen = true;
    unawaited(_setWindowAspectRatio(0));
    notifyListeners();
  }

  /// 外部窗口管理器通知：离开全屏
  void onWindowLeaveFullScreen() {
    _isNativeFullScreen = false;
    if (_isFullScreen) {
      _isFullScreen = false;
    }
    if (isAppMirror || isIos) {
      onWindowResized();
    } else {
      unawaited(_fitWindowToCurrentAspect());
    }
    notifyListeners();
  }

  /// 外部窗口管理器通知：原生最大化时不进入应用沉浸全屏。
  void onWindowMaximize() {
    _isNativeMaximized = true;
    unawaited(_setWindowAspectRatio(0));
    if (isAppMirror) _scheduleFusionDisplayResize();
  }

  /// 外部窗口管理器通知：退出原生最大化后重新贴合并锁定比例。
  void onWindowUnmaximize() {
    _isNativeMaximized = false;
    if (isAppMirror || isIos) {
      onWindowResized();
    } else {
      unawaited(_fitWindowToCurrentAspect());
    }
  }

  /// 用户拖动缩放期间持续收敛，抵消固定标题栏、底栏及右侧工具栏带来的黑边。
  void onWindowResized() {
    if (isAppMirror) {
      _scheduleFusionDisplayResize();
      return;
    }
    if (_isFullScreen || _isNativeFullScreen || (_isNativeMaximized && !isIos)) {
      return;
    }
    // USB Viewer 也会逐帧报告布局变化，只在最后一次布局稳定后校正窗口。
    if (!isIos && !(_resizeThrottleTimer?.isActive ?? false)) {
      _resizeThrottleTimer = Timer(const Duration(milliseconds: 16), () {
        unawaited(_fitWindowToCurrentAspect());
      });
    }
    _resizeSettleTimer?.cancel();
    _resizeSettleTimer = Timer(const Duration(milliseconds: 80), () async {
      if (_orientationSettleTimer?.isActive ?? false) return;
      // macOS 在缩放开始前就会通知 maximize，缩小后可能没有 unmaximize。
      if (isIos && _isNativeMaximized) {
        try {
          if (await windowManager.isMaximized()) return;
          _isNativeMaximized = false;
        } on MissingPluginException {
          return;
        } on PlatformException {
          return;
        }
      }
      await _fitWindowToCurrentAspect();
    });
  }

  /// 视频流分辨率改变时（如设备横竖屏切换），自动调整独立窗口贴合当前画面比例。
  void onVideoSizeChanged(int width, int height) {
    if (isAppMirror) {
      if (width > 0 && height > 0) _lastVideoAspect = width / height;
      _lastFusionFrameWidth = width;
      _lastFusionFrameHeight = height;
      _finishFusionResizeIfReady();
      return;
    }
    if (_isFullScreen || _isNativeFullScreen || _isNativeMaximized) return;
    if (width > 0 && height > 0) {
      final aspect = width / height;
      final oldAspect = _lastVideoAspect;
      _lastVideoAspect = aspect;
      final orientationChanged = oldAspect != null &&
          (oldAspect < 1) != (aspect < 1);
      if (Platform.isMacOS &&
          (orientationChanged || (_orientationSettleTimer?.isActive ?? false))) {
        // Android 自身会输出斜转过渡帧，先保持窗口稳定，让原生动画完整显示。
        _scheduleOrientationFit(aspect);
      } else {
        _pendingRotationAspect = aspect;
        unawaited(_fitPendingRotation());
      }
    } else {
      unawaited(_fitWindowToCurrentAspect());
    }
  }

  /// 拖动结束后回传 viewport 尺寸，不让设备帧变化反向调整桌面窗口。
  void _scheduleFusionDisplayResize() {
    if (newDisplay == null || _disposed) return;
    if (!_isLoading && _errorMessage == null && !_isFusionResizing) {
      _isFusionResizing = true;
      notifyListeners();
    }
    _fusionResizeTimer?.cancel();
    _fusionResizeTimer = Timer(const Duration(milliseconds: 160), () {
      if (_disposed || _isLoading || _errorMessage != null) return;
      final box = _viewerKey.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || box.size.isEmpty) {
        _finishFusionResize();
        return;
      }
      final resizer = _fusionResizer ??= FusionDisplayResizer();
      final geometry = resizer.requestFor(box.size.width, box.size.height);
      if (geometry == null) {
        if (_pendingFusionGeometry == null) {
          _finishFusionResize();
        }
        return;
      }
      _pendingFusionGeometry = geometry;
      _fusionDensityApplied = false;
      _fusionResizeDeadline?.cancel();
      _fusionResizeDeadline = Timer(const Duration(seconds: 5), _finishFusionResize);
      final service = ref.read(embeddedScrcpyServiceProvider);
      final epoch = _fusionResizeEpoch;
      final queue = _fusionUpdateQueue ??= FusionDisplayUpdateQueue(
        sendResize: (target) {
          if (_disposed || epoch != _fusionResizeEpoch) {
            return Future<bool>.value(false);
          }
          return service.sendControl(
            deviceId: deviceId,
            controlMessage: target.resizeMessage,
          );
        },
        setDensity: (target) {
          if (_disposed || epoch != _fusionResizeEpoch) {
            return Future<bool>.value(false);
          }
          return service.setFusionDisplayDensity(deviceId, target);
        },
      );
      unawaited(queue.submit(geometry).then<void>((applied) {
        if (_disposed || epoch != _fusionResizeEpoch ||
            !identical(_pendingFusionGeometry, geometry)) {
          return;
        }
        if (!applied) {
          resizer.retryLast();
          debugPrint('Failed to resize fusion display or update density for $deviceId');
          _finishFusionResize();
          return;
        }
        _fusionDensityApplied = true;
        _finishFusionResizeIfReady();
      }, onError: (Object error, StackTrace stack) {
        if (_disposed || epoch != _fusionResizeEpoch ||
            !identical(_pendingFusionGeometry, geometry)) {
          return;
        }
        resizer.retryLast();
        debugPrint('Failed to resize fusion display for $deviceId: $error');
        _finishFusionResize();
      }));
    });
  }

  /// 新视频尺寸和 density 都已生效后，撤掉模糊过渡层。
  void _finishFusionResizeIfReady() {
    final target = _pendingFusionGeometry;
    if (target == null || !_fusionDensityApplied) return;
    if (_lastFusionFrameWidth == target.width &&
        _lastFusionFrameHeight == target.height) {
      _finishFusionResize();
    }
  }

  void _finishFusionResize() {
    _fusionResizeDeadline?.cancel();
    _pendingFusionGeometry = null;
    if (!_isFusionResizing) return;
    _isFusionResizing = false;
    notifyListeners();
  }

  /// USB 首帧和转屏立即贴合。最大化期间也要记住最新比例，供还原时使用。
  Future<void> onIosVideoGeometryChanged(
    int width,
    int height,
    Size viewport,
  ) async {
    if (_disposed || !isIos || width <= 0 || height <= 0 || viewport.isEmpty) {
      return;
    }
    final previousAspect = _lastVideoAspect;
    _lastVideoAspect = width / height;
    if (_lastVideoAspect == previousAspect || _isApplyingWindowAutoFit) {
      onWindowResized();
      return;
    }
    await _fitWindowToCurrentAspect(
      aspectRatio: _lastVideoAspect,
      viewerW: viewport.width,
      viewerH: viewport.height,
    );
  }

  /// 等手机原生旋转帧播完，再按最后收到的视频比例调整窗口。
  void _scheduleOrientationFit(double aspect) {
    _orientationSettleTimer?.cancel();
    _orientationSettleTimer = Timer(const Duration(milliseconds: 350), () {
      _pendingRotationAspect = aspect;
      unawaited(_fitPendingRotation());
    });
  }

  /// 旋转动画进行中若收到更新的帧尺寸，动画结束后继续贴合最新比例。
  Future<void> _fitPendingRotation() async {
    if (_isApplyingWindowAutoFit || _isFittingPendingRotation) return;
    _isFittingPendingRotation = true;
    try {
      while (_pendingRotationAspect != null) {
        final aspect = _pendingRotationAspect!;
        _pendingRotationAspect = null;
        await _fitWindowToCurrentAspect(
          aspectRatio: aspect,
          preserveViewerLongSide: !isIos && !isHarmony,
          animateOrientationChange: true,
        );
      }
    } finally {
      _isFittingPendingRotation = false;
    }
  }

  /// 切换窗口置顶状态
  Future<void> toggleAlwaysOnTop() async {
    final nextState = !_isAlwaysOnTop;
    final updated = await _setAlwaysOnTop(nextState);
    if (updated) {
      _isAlwaysOnTop = nextState;
      notifyListeners();
    }
  }

  /// 外部（如全局设置更新或本地存储就绪）主动同步窗口置顶状态
  Future<void> updateAlwaysOnTop(bool value) async {
    if (_isAlwaysOnTop == value) return;
    final updated = await _setAlwaysOnTop(value);
    if (updated) {
      _isAlwaysOnTop = value;
      notifyListeners();
    }
  }

  /// 设置窗口置顶；脚本直启时 macOS 自定义 channel 可能缺失，降级为 window_manager。
  Future<bool> _setAlwaysOnTop(bool value) async {
    var handled = false;
    if (Platform.isMacOS) {
      handled = await _invokeNativeWindowMethod('setAlwaysOnTop', value);
    }
    if (handled) return true;

    try {
      await windowManager.setAlwaysOnTop(value);
      return true;
    } catch (e) {
      debugPrint('Failed to set always on top: $e');
      return false;
    }
  }

  /// 调用 macOS 原生窗口通道；通道缺失说明当前不是 desktop_multi_window 创建的子窗口。
  Future<bool> _invokeNativeWindowMethod(
    String method, [
    Object? arguments,
  ]) async {
    try {
      await _windowChannel.invokeMethod(method, arguments);
      return true;
    } on MissingPluginException {
      return false;
    } catch (e) {
      debugPrint('Failed to invoke window method $method: $e');
      return false;
    }
  }

  /// 双击黑边事件处理：退出全屏或自适应窗口尺寸
  void handleDoubleTap(BuildContext context, PointerDownEvent e) async {
    final aspectRatio = await _resolveCurrentAspectRatio();
    if (!context.mounted || aspectRatio <= 0) return;

    final renderBox =
        _viewerKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) return;
    final viewerSize = renderBox.size;
    final double viewerW = viewerSize.width;
    final double viewerH = viewerSize.height;
    if (viewerW <= 0 || viewerH <= 0) return;

    final localPos = renderBox.globalToLocal(e.position);
    final containerRatio = viewerW / viewerH;

    // 检测双击点是否落在黑边区域
    bool isOnBlackBorder = false;
    if (containerRatio > aspectRatio) {
      // 容器偏宽，左右两侧存在黑边
      final textureW = viewerH * aspectRatio;
      final leftBorder = (viewerW - textureW) / 2;
      final rightBorder = (viewerW + textureW) / 2;
      if (localPos.dx < leftBorder || localPos.dx > rightBorder) {
        isOnBlackBorder = true;
      }
    } else if (containerRatio < aspectRatio) {
      // 容器偏窄，上下两侧存在黑边
      final textureH = viewerW / aspectRatio;
      final topBorder = (viewerH - textureH) / 2;
      final bottomBorder = (viewerH + textureH) / 2;
      if (localPos.dy < topBorder || localPos.dy > bottomBorder) {
        isOnBlackBorder = true;
      }
    }

    if (isOnBlackBorder) {
      if (_isFullScreen) {
        // 如果是全屏，则退出全屏
        toggleFullScreen(context, false);
      } else {
        // 非全屏下双击黑边，自动缩放窗口以贴合设备宽高比
        Future.delayed(const Duration(milliseconds: 50), () {
          unawaited(_fitWindowToCurrentAspect(aspectRatio: aspectRatio));
        });
      }
    } else {
      debugPrint(
        '[MirrorWindow] Double tap on device screen, ignore fullscreen toggle.',
      );
    }
  }

  /// 处理拖拽文件/APK 的逻辑
  Future<void> handleDrop(BuildContext context, List<XFile> files) async {
    if (files.isEmpty) return;

    final appService = ref.read(appManagementServiceProvider);
    final fileService = ref.read(fileManagerServiceProvider);
    final hdcService = ref.read(hdcServiceProvider);
    final transferNotifier = ref.read(transferListProvider.notifier);

    for (final file in files) {
      if (!context.mounted) return;
      final isApk = file.path.toLowerCase().endsWith('.apk');
      final isHap = file.path.toLowerCase().endsWith('.hap') ||
          file.path.toLowerCase().endsWith('.hsp');
      final isPackage = isHarmony ? isHap : isApk;
      final taskId = '${DateTime.now().millisecondsSinceEpoch}_${file.name}';

      // 往全局传输列表中添加一个新任务
      transferNotifier.addTask(
        TransferTask(
          id: taskId,
          name: file.name,
          deviceId: deviceId,
          isApk: isPackage,
        ),
      );

      if (context.mounted) {
        final startTip = isHarmony
            ? (isHap
                ? context.l10n.t('installingHap')
                : context.l10n.t('uploadingFile'))
            : (isApk
                ? context.l10n.t('installingApk')
                : context.l10n.t('uploadingFile'));
        AppToast.show(context, startTip);
      }

      try {
        // 执行安装或文件推送（鸿蒙推送到 /data/local/tmp/，安卓推送到 /sdcard/Download/）
        final AdbResult result;
        if (isHarmony) {
          if (isHap) {
            result = await hdcService.installApp(deviceId, file.path);
          } else {
            result = await fileService.push(
              deviceId,
              file.path,
              '/data/local/tmp/',
            );
          }
        } else {
          result = isApk
              ? await appService.installApk(deviceId, file.path)
              : await fileService.push(deviceId, file.path, '/sdcard/Download/');
        }

        // 更新任务结果状态
        transferNotifier.updateTask(
          id: taskId,
          isDone: true,
          isSuccess: result.isSuccess,
          error: result.isSuccess ? null : result.message,
        );

        if (!context.mounted) return;

        // 根据结果拼装提示文案
        final String message;
        if (isHarmony) {
          if (isHap) {
            message = result.isSuccess
                ? context.l10n
                      .t('hapInstallSuccess')
                      .replaceAll('{name}', file.name)
                : context.l10n
                      .t('hapInstallFailed')
                      .replaceAll('{name}', file.name)
                      .replaceAll('{error}', result.message);
          } else {
            message = result.isSuccess
                ? (isApk
                      ? context.l10n.t('harmonyApkNotice')
                      : context.l10n
                            .t('harmonyUploadSuccess')
                            .replaceAll('{name}', file.name))
                : context.l10n
                      .t('fileUploadFailed')
                      .replaceAll('{name}', file.name)
                      .replaceAll('{error}', result.message);
          }
        } else {
          message = isApk
              ? (result.isSuccess
                    ? context.l10n
                          .t('apkInstallSuccess')
                          .replaceAll('{name}', file.name)
                    : context.l10n
                          .t('apkInstallFailed')
                          .replaceAll('{name}', file.name)
                          .replaceAll('{error}', result.message))
              : (result.isSuccess
                    ? context.l10n
                          .t('fileUploadSuccess')
                          .replaceAll('{name}', file.name)
                    : context.l10n
                          .t('fileUploadFailed')
                          .replaceAll('{name}', file.name)
                          .replaceAll('{error}', result.message));
        }

        AppToast.show(context, message, isError: !result.isSuccess);
      } catch (e) {
        transferNotifier.updateTask(
          id: taskId,
          isDone: true,
          isSuccess: false,
          error: e.toString(),
        );
        if (context.mounted) {
          AppToast.show(context, '${file.name}: $e', isError: true);
        }
      }
    }
  }
  void triggerIdentifyForegroundApp() {
    _identifyTimer?.cancel();
    final settings = ref.read(appSettingsProvider);
    // 使用设置中的秒数作为防抖时间，避免频繁点击导致 ADB 进程拥堵
    _identifyTimer = Timer(Duration(seconds: settings.autoIdentifyInterval), identifyForegroundApp);
  }
  Future<void> identifyForegroundApp() async {
    if (_isIdentifyingApp) return;
    final isOnline = ref.read(deviceOnlineProvider(deviceId));
    if (!isOnline || _isLoading || errorMessage != null) return;
    _isIdentifyingApp = true;
    try {
      final appInfo = await ref.read(foregroundAppServiceProvider).foregroundApp(deviceId);
      _currentPackageName = appInfo.packageName;
      if (_currentPackageName!.isEmpty) {
        _currentForegroundPackage = null;
      } else {
        final pkgs = ref.read(packagesProvider(deviceId)).value ??
            await ref.read(appManagementServiceProvider).loadPackageCache(deviceId);
        
        AdbPackage? matched;
        if (pkgs != null && pkgs.isNotEmpty) {
          final idx = pkgs.indexWhere((p) => p.name == _currentPackageName);
          if (idx != -1) {
            matched = pkgs[idx];
          }
        }

        if (matched != null && matched.iconLocalPath != null) {
          _currentForegroundPackage = matched;
        } else {
          _currentForegroundPackage = matched ?? AdbPackage(name: _currentPackageName!, label: _currentPackageName);
          
          // 异步从设备拉取该应用的图标与元数据
          final targetPkgName = _currentPackageName;
          unawaited(() async {
            try {
              final singleInfo = await ref.read(appManagementServiceProvider).getSinglePackageInfo(deviceId, targetPkgName!);
              if (singleInfo != null && singleInfo.iconLocalPath != null && _currentPackageName == targetPkgName) {
                _currentForegroundPackage = singleInfo;
                notifyListeners();
              }
            } catch (_) {}
          }());
        }
      }
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to identify foreground app: $e');
    } finally {
      _isIdentifyingApp = false;
    }
  }
  /// 更新前台应用详情
  void updateForegroundPackageFromList(List<AdbPackage> packages) {
    if (_currentPackageName == null || _currentPackageName!.isEmpty) {
      _currentForegroundPackage = null;
    } else {
      final matched = packages.firstWhere(
        (p) => p.name == _currentPackageName,
        orElse: () => AdbPackage(name: _currentPackageName!),
      );
      if (matched.iconLocalPath != null) {
        _currentForegroundPackage = matched;
      } else {
        _currentForegroundPackage = matched;
        
        // 异步从设备拉取该应用的图标与元数据
        final targetPkgName = _currentPackageName;
        unawaited(() async {
          try {
            final singleInfo = await ref.read(appManagementServiceProvider).getSinglePackageInfo(deviceId, targetPkgName!);
            if (singleInfo != null && singleInfo.iconLocalPath != null && _currentPackageName == targetPkgName) {
              _currentForegroundPackage = singleInfo;
              notifyListeners();
            }
          } catch (_) {}
        }());
      }
    }
    notifyListeners();
  }

  // ==================== 内部私有方法 (Private Methods) ====================

  /// 解析屏幕宽高比
  double _getAspectRatio(String? resolutionStr) {
    if (resolutionStr == null || resolutionStr == '-') return 9 / 16;
    final match = RegExp(r'(\d+)\s*[xX]\s*(\d+)').firstMatch(resolutionStr);
    if (match != null) {
      final w = int.parse(match.group(1)!);
      final h = int.parse(match.group(2)!);
      if (w > 0 && h > 0) {
        return w / h;
      }
    }
    return 9 / 16;
  }

  /// 启动时自动适配窗口大小以消除黑边。
  void _autoFitWindowOnStart() {
    int attempts = 0;
    Timer.periodic(const Duration(milliseconds: 200), (timer) async {
      attempts++;
      if (_disposed || attempts > 25) { // 最多尝试 5 秒
        timer.cancel();
        return;
      }

      if (_isFullScreen) {
        timer.cancel();
        return;
      }

      final renderBox = _viewerKey.currentContext?.findRenderObject() as RenderBox?;
      if (renderBox == null) return;
      final viewerSize = renderBox.size;
      final double viewerW = viewerSize.width;
      final double viewerH = viewerSize.height;
      if (viewerW <= 0 || viewerH <= 0) return;

      // 仅当 scrcpy 视频流尺寸已经成功加载时才继续，这避免了前期的 adb 命令拥堵
      Map<dynamic, dynamic>? size;
      try {
        size = isHarmony
            ? ref.read(harmonyMirrorServiceProvider).getVideoSize(deviceId)
            : ref.read(embeddedScrcpyServiceProvider).getVideoSize(deviceId);
      } catch (_) {}
      if (size == null || size['width'] == null || size['width'] <= 0 || size['height'] == null || size['height'] <= 0) {
        return;
      }

      timer.cancel(); // 已经获取到流尺寸，立即取消定时器，确保 adb 只执行一次
      await _fitWindowToCurrentAspect(viewerW: viewerW, viewerH: viewerH);
    });
  }

  /// 按当前 scrcpy 画面比例修正独立窗口尺寸，避免拉伸 Texture 导致触控坐标偏移。
  Future<void> _fitWindowToCurrentAspect({
    double? aspectRatio,
    double? viewerW,
    double? viewerH,
    bool preserveViewerLongSide = false,
    bool animateOrientationChange = false,
  }) async {
    if (_disposed ||
        _isApplyingWindowAutoFit ||
        _isFullScreen ||
        _isNativeFullScreen ||
        _isNativeMaximized) {
      return;
    }
    final activeMirror = isIos
        ? ref.read(activeIosMirrorProvider(deviceId))
        : (isHarmony
            ? ref.read(activeHarmonyMirrorProvider(deviceId))
            : ref.read(activeEmbeddedMirrorProvider(deviceId)));
    if (activeMirror == null) return;

    final renderBox =
        _viewerKey.currentContext?.findRenderObject() as RenderBox?;
    final viewerSize = renderBox?.size;
    final width = viewerW ?? viewerSize?.width ?? 0;
    final height = viewerH ?? viewerSize?.height ?? 0;
    if (width <= 0 || height <= 0) return;

    _isApplyingWindowAutoFit = true;
    try {
      final targetAspect = aspectRatio ?? await _resolveCurrentAspectRatio();
      if (targetAspect <= 0) return;
      await _setWindowAspectRatio(0);
      await MirrorWindowFrameAdapter.fitWindowToAspectRatio(
        windowChannel: _windowChannel,
        aspectRatio: targetAspect,
        viewerW: width,
        viewerH: height,
        preserveViewerLongSide: preserveViewerLongSide,
        animateOrientationChange: animateOrientationChange,
        minimumWindowSize: isIos ? _minimumWindowSize : Size.zero,
      );
      await _lockWindowAspectRatioForChrome(targetAspect);
    } finally {
      _isApplyingWindowAutoFit = false;
      if (_pendingRotationAspect != null && !_isFittingPendingRotation) {
        unawaited(_fitPendingRotation());
      }
    }
  }

  /// 用“投屏画面比例 + 标题栏/工具栏高度”锁定窗口缩放比例。
  Future<void> _lockWindowAspectRatioForChrome(double contentAspect) async {
    if (_isFullScreen || _isNativeFullScreen || _isNativeMaximized) return;
    try {
      await Future<void>.delayed(const Duration(milliseconds: 16));
      final frame = await MirrorWindowFrameAdapter.getWindowFrame(_windowChannel);
      final currentWidth = (frame != null && frame.width > 0)
          ? frame.width
          : (await windowManager.getSize()).width;
      final contentWidth = currentWidth - mirrorWindowSideChromeWidth;
      if (contentWidth > 0 && contentAspect > 0) {
        final lockedHeight =
            contentWidth / contentAspect + mirrorWindowTopChromeHeight;
        if (lockedHeight > 0) {
          await _setWindowAspectRatio(currentWidth / lockedHeight);
          return;
        }
      }
      final currentHeight = (frame != null && frame.height > 0)
          ? frame.height
          : (await windowManager.getSize()).height;
      if (currentWidth > 0 && currentHeight > 0) {
        await _setWindowAspectRatio(currentWidth / currentHeight);
        return;
      }
    } catch (e) {
      debugPrint('Failed to get window size for aspect lock: $e');
    }
    final frame = await MirrorWindowFrameAdapter.getWindowFrame(_windowChannel);
    if (frame == null || frame.width <= 0 || frame.height <= 0) return;
    await _setWindowAspectRatio(frame.width / frame.height);
  }

  Future<void> _setWindowAspectRatio(double aspectRatio) async {
    try {
      await windowManager.setAspectRatio(aspectRatio);
    } catch (e) {
      debugPrint('Failed to set window aspect ratio: $e');
    }
  }

  Future<double> _resolveCurrentAspectRatio() async {
    // iOS 没有 scrcpy 显示参数，首帧前保持当前窗口，避免误用 9:16。
    if (isIos) return _lastVideoAspect ?? 0;
    final overviewAsync = ref.read(deviceOverviewProvider(deviceId));
    final resolution = overviewAsync.maybeWhen(
      data: (overview) => overview.physicalResolution,
      orElse: () => null,
    );
    return _aspectResolver.resolveNow(
      ref: ref,
      deviceId: deviceId,
      resolution: resolution,
      fallbackAspect: _getAspectRatio,
    );
  }

  /// 打开前台应用的新投屏窗口，自动适配大小。
  Future<void> openAppMirrorWindow(BuildContext context) async {
    final package = _currentForegroundPackage;
    if (package == null) return;
    final mirrorTitleTemplate = context.l10n.t('screenMirrorTitle');

    try {
      final overviewAsync = ref.read(deviceOverviewProvider(deviceId));
      final resolution = overviewAsync.maybeWhen(
        data: (overview) => overview.physicalResolution,
        orElse: () => null,
      );

      final videoSize = ref
          .read(embeddedScrcpyServiceProvider)
          .getVideoSize(deviceId);
      final registered = ref.read(deviceRegistryProvider);
      RegisteredDevice? device;
      for (final candidate in registered) {
        if (candidate.id == deviceId || candidate.connections.contains(deviceId)) {
          device = candidate;
          break;
        }
      }
      final result = await ref.read(appMirrorLaunchCoordinatorProvider).open(
        AppMirrorLaunchRequest(
          deviceId: deviceId,
          packageName: package.name,
          appName: package.displayName,
          mirrorTitleTemplate: mirrorTitleTemplate,
          alwaysOnTop: _isAlwaysOnTop,
          device: device,
          physicalResolution: resolution,
          videoWidth: videoSize?['width'],
          videoHeight: videoSize?['height'],
        ),
      );
      if (context.mounted && result.kind == AppMirrorLaunchKind.existingFusion) {
        AppToast.show(context, context.l10n.t('fusionExistingWindow'));
      }
      if (context.mounted && result.kind == AppMirrorLaunchKind.primaryUnknown) {
        AppToast.show(context, context.l10n.t('fusionDetectionFallback'));
      }
    } catch (e) {
      if (context.mounted) {
        AppToast.show(
          context,
          context.l10n
              .t('appMirroringFailed')
              .replaceAll('{name}', package.displayName)
              .replaceAll('{error}', e.toString()),
          isError: true,
        );
      }
    }
  }

  /// 副屏错误页的显式回退操作；先停旧会话以免迁移守护再次抢走 Task。
  Future<void> openPrimaryMirrorWindow(BuildContext context) async {
    if (startApp == null) return;
    final mirrorTitleTemplate = context.l10n.t('screenMirrorTitle');
    try {
      await forceStopMirroring();
      await ref.read(appMirrorLaunchCoordinatorProvider).open(
        AppMirrorLaunchRequest(
          deviceId: deviceId,
          packageName: startApp!,
          appName: startApp!,
          mirrorTitleTemplate: mirrorTitleTemplate,
          alwaysOnTop: _isAlwaysOnTop,
          physicalDeviceKey: physicalDeviceKey,
          forcePrimary: true,
        ),
      );
      await windowManager.close();
    } catch (e) {
      if (context.mounted) {
        AppToast.show(context, context.l10n.t('appMirroringFailed')
            .replaceAll('{error}', e.toString()), isError: true);
      }
    }
  }
}
