import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'core/ios/ios_control_gateway.dart';
import 'dart:ui';
import 'dart:isolate';
import 'dart:developer' as developer;
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/any_deck_app.dart';
import 'app/window/apk/apk_open_coordinator.dart';
import 'app/window/apk/apk_details_window_app.dart';
import 'app/window/desktop_window_manager_service.dart';
import 'app/window/mirror/mirror_window_app.dart';
import 'app/window/mirror/app_mirror_window_creation_gate.dart';
import 'app/window/console/console_window_app.dart';
import 'app/window/dlna/dlna_player_window_app.dart';
import 'app/window/version_distribution/android_version_distribution_window_app.dart';
import 'app/window/multi_window_compat.dart';

import 'app/settings/app_settings_controller.dart';
import 'core/diagnostics/service_diagnostics_store.dart';
import 'features/diagnostics/controller/service_diagnostics_controller.dart';
import 'core/logging/log_service.dart';
import 'core/process/tool_path_resolver.dart';
import 'core/logging/app_log_capture.dart';
import 'core/logging/app_log_recorder.dart';
import 'features/overview/controller/dashboard_sidebar_controller.dart';
import 'features/devices/controller/quick_start_controller.dart';
import 'features/overview/controller/device_tabs_controller.dart';

/// 应用入口，ProviderScope 负责承载全局 Riverpod 依赖图。
void main(List<String> args) {
  // Binding 与 runApp 保持同一个 Zone，启动期及异步未处理异常写入本地日志。
  runZonedGuarded(() => _startApplication(args), (error, stack) {
    AppLogRecorder.instance.record('$error\n$stack', tag: 'uncaught', level: 'E');
    // Windows WIN32 图形进程没有控制台句柄，直接写 stderr 会再次抛出 errno=6。
    if (!Platform.isWindows) {
      try {
        stderr.writeln('$error\n$stack');
      } catch (_) {}
    }
  });
}

Future<void> _startApplication(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  // 主窗口及子 Engine 都在创建 CLI 服务前恢复路径覆盖。
  final preferences = await SharedPreferences.getInstance();
  await loadToolPathSettings(preferences: preferences);
  // 后台补全图形环境缺少的 HDC 路径，避免阻塞窗口启动。
  unawaited(resolveHarmonyToolPath());
  installAppLogCapture();
  final logWindowId = args.firstOrNull == 'multi_window' && args.length > 1
      ? args[1]
      : '';
  await AppLogRecorder.instance.initialize(logWindowId);

  // 修复在 macOS/桌面端因焦点切换或系统合成事件导致的 KeyUpEvent 断言 crash 错误。
  // 当 Flutter 接收到 KeyUpEvent，但其内部 HardwareKeyboard 并没有记录对应的 KeyDownEvent 时，
  // 拦截并丢弃该事件以防止在 Debug 模式下抛出 AssertionError 导致红屏或崩溃。
  final originalOnKeyData = PlatformDispatcher.instance.onKeyData;
  PlatformDispatcher.instance.onKeyData = (KeyData data) {
    try {
      final dynamic binding = ServicesBinding.instance;
      final dynamic manager = binding.keyEventManager;
      if (manager.transitMode.toString().endsWith('rawKeyData')) {
        return false;
      }
    } catch (_) {}
    if (data.type == KeyEventType.up) {
      final physicalKey = PhysicalKeyboardKey(data.physical);
      if (!HardwareKeyboard.instance.physicalKeysPressed.contains(
        physicalKey,
      )) {
        debugPrint(
          '[KeyAssertionFix] Suppressed mismatched KeyUpEvent for physicalKey: $physicalKey',
       );
        return true; // 返回 true 表示事件已消费，不再向下游分发
      }
    }
    return originalOnKeyData?.call(data) ?? false;
  };

  //如果是多窗口
  if (args.firstOrNull == 'multi_window') {
    //打印下日志
    debugPrint('多窗口参数$args');
    final windowId = args[1];
    final Map<String, dynamic> argument;
    if (args[2].isEmpty) {
      argument = const <String, dynamic>{};
    } else if (args[2].startsWith('{')) {
      argument = jsonDecode(args[2]) as Map<String, dynamic>;
    } else {
      argument = <String, dynamic>{};
      for (final part in args[2].split('&')) {
        final kv = part.split('=');
        if (kv.length == 2) {
          argument[Uri.decodeComponent(kv[0])] = Uri.decodeComponent(kv[1]);
        }
      }
    }

    final type = argument['type'] as String?;
    final windowName = type == 'apk_details'
        ? 'apk_details_window_$windowId'
        : type == 'mirror'
        ? 'mirror_window_$windowId'
        : type == 'console'
            ? 'console_window_$windowId'
            : type == 'dlna_player'
                ? 'dlna_player_window_$windowId'
            : type == 'version_distribution'
                ? 'version_distribution_window_$windowId'
                : 'sub_window_$windowId';
    PlatformDispatcher.instance.setIsolateDebugName(windowName);

    // 获取当前子窗口 of VM Service URI 和 Isolate ID 并输出，用于在 DevTools 中连接调试
    developer.Service.getInfo().then((info) {
      final uri = info.serverUri;
      if (uri != null) {
        final isolateId = developer.Service.getIsolateId(Isolate.current);
        if (isolateId != null) {
          final encodedUri = Uri.encodeComponent(uri.toString());
          final encodedIsolateId = Uri.encodeComponent(isolateId);
          debugPrint(
            '\n======================================================',
          );
          debugPrint('[$windowName] Sub-window Isolate Info:');
          debugPrint('Isolate Name: $windowName');
          debugPrint('Isolate ID: $isolateId');
          debugPrint('VM Service URI: $uri');
          debugPrint(
            '\nConstructed DevTools Link (assuming default port 9100):',
          );
          debugPrint(
            'http://127.0.0.1:9100/#/inspector?uri=$encodedUri&isolateId=$encodedIsolateId',
          );
          debugPrint(
            '\n*(Note: If your DevTools port is not 9100, replace "127.0.0.1:9100" in the link above with the actual DevTools port from your browser)*',
          );
          debugPrint(
            '======================================================\n',
          );
        }
      }
    });

    try {
      if (type == 'apk_details') {
        await configureCurrentAdbManageSubWindow(argument);
        runApp(ProviderScope(
          overrides: [windowIdProvider.overrideWithValue(windowId)],
          child: AppLogScope(child: ApkDetailsWindowApp(argument: argument)),
        ));
      } else if (type == 'mirror') {
        await configureCurrentAdbManageSubWindow(
          argument,
          showWhenReady: false,
        );
        //投屏窗口
        runApp(
          ProviderScope(
            overrides: [windowIdProvider.overrideWithValue(windowId)],
            child: AppLogScope(
              child: MirrorWindowApp(windowId: windowId, argument: argument),
            ),
          ),
        );
        WidgetsBinding.instance.addPostFrameCallback((_) {
          unawaited(showCurrentAdbManageSubWindow());
        });
      } else if (type == 'console') {
        await configureCurrentAdbManageSubWindow(argument);
        //控制台窗口
        runApp(
          ProviderScope(
            overrides: [windowIdProvider.overrideWithValue(windowId)],
            child: AppLogScope(
              child: ConsoleWindowApp(windowId: windowId, argument: argument),
            ),
          ),
        );
      } else if (type == 'dlna_player') {
        MediaKit.ensureInitialized();
        await configureCurrentAdbManageSubWindow(
          argument,
          showWhenReady: false,
        );
        runApp(
          ProviderScope(
            overrides: [windowIdProvider.overrideWithValue(windowId)],
            child: AppLogScope(
              child: DlnaPlayerWindowApp(windowId: windowId),
            ),
          ),
        );
      } else if (type == 'version_distribution') {
        await configureCurrentAdbManageSubWindow(argument);
        // Android 平台与 API 版本分布独立窗口
        runApp(
          ProviderScope(
            overrides: [windowIdProvider.overrideWithValue(windowId)],
            child: AppLogScope(
              child: AndroidVersionDistributionWindowApp(
                windowId: windowId,
                argument: argument,
              ),
            ),
          ),
        );
      } else {
        // 已移除的窗口类型和未知参数不再回退到模拟器管理窗口。
        debugPrint('Unsupported sub-window type: $type');
        await windowManager.ensureInitialized();
        await windowManager.destroy();
      }
    } catch (e, stack) {
      AppLogRecorder.instance.record(
        'Sub-window [$windowName] failed to launch: $e\n$stack',
        tag: 'window',
        level: 'E',
      );
    }
    return;
  }

  await DesktopWindowManagerService.initialize();
  // 在设备注册表合并本次发现之前，固定启动时的历史状态。
  final quickStart = QuickStartController(preferences);
  final container = ProviderContainer(
    overrides: [quickStartProvider.overrideWith(() => quickStart)],
  );
  DesktopWindowManagerService.setProviderContainer(container);
  // 预热主窗口全局日志服务，确保跨窗口通道处理方法在主窗口提前就绪
  container.read(logHistoryProvider);
  await AppMirrorWindowCreationGate.initializeMain();
  await restoreDeviceTabs(container);
  if (Platform.isMacOS) {
    await container.read(sidebarVisibleProvider.notifier).restore();
    await ApkOpenCoordinator(container).initialize();
    await IosControlGateway.initializeHost();
  } else if (Platform.isWindows) {
    await container.read(sidebarVisibleProvider.notifier).restore();
    final paths = args.firstOrNull == '--open-package' ? args.skip(1) : args;
    await ApkOpenCoordinator(container).initialize(
      startupFiles: paths.where((path) => File(path).isAbsolute).toList(),
    );
    // Windows 子窗口与 MCP 同样复用主引擎的 WDA 连接，按设备串行执行。
    await IosControlGateway.initializeHost();
  }
  //主窗口
  runApp(UncontrolledProviderScope(container: container, child: const AnyDeckApp()));
  // 仅主窗口首帧后执行，子窗口、托盘唤起和路由切换都不会重复触发。
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final diagnostics = container.read(serviceDiagnosticsProvider.notifier);
    unawaited(diagnostics.runOnStartup(ServiceDiagnosticsStore(preferences)));
  });
}
