import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;
import '../../core/providers/modules/device_tracking_providers.dart';
import 'adb_snapshot_bridge.dart';
import '../../core/network/host_network_service.dart';
import '../../core/providers/modules/adb_reconnect_provider.dart';
import '../../core/providers/modules/harmony_wireless_connection_provider.dart';
import '../../core/providers/modules/adb_wireless_connection_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/ios/ios_control_gateway.dart';
import '../../core/device_share/device_share_provider.dart';
import '../shortcuts/window_shortcut.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:any_deck/app/l10n/app_localized_values.dart';
import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/window/multi_window_compat.dart';
import 'package:any_deck/app/theme/app_icon.dart';
import 'model/desktop_chrome_policy.dart';
import 'virtual_camera_tray_menu.dart';
import 'package:any_deck/features/mcp/controller/mcp_server_controller.dart';

/// 桌面端窗口与系统托盘管理服务。
class DesktopWindowManagerService {
  DesktopWindowManagerService._();

  static final _trayListener = _AppTrayListener();
  static final _windowListener = _AppWindowListener();

  static ProviderContainer? _providerContainer;
  static List<MenuItem> _cameraItems = const [];
  static bool _isMcpRunning = false;
  static String _currentLangCode = 'zh';

  static final _snapshots = AdbSnapshotBridge();
  static AppLifecycleListener? _lifecycle;
  static Future<void>? _cleanup;
  static Future<void>? _exit;

  /// 系统退出请求、托盘、设置页和快捷键共用同一次释放。
  static Future<void> shutdown() => _cleanup ??= _release();

  static Future<void> _release() async {
    final container = _providerContainer;
    if (container != null && container.read(adbReconnectProvider.exists)) {
      container.read(adbReconnectProvider.notifier).stop();
    }
    if (container != null && container.read(harmonyWirelessConnectionProvider.exists)) {
      container.read(harmonyWirelessConnectionProvider.notifier).stop();
    }
    if (container != null && container.read(adbWirelessConnectionProvider.exists)) {
      container.read(adbWirelessConnectionProvider.notifier).shutdown();
    }
    if (container != null && container.read(deviceDiscoveryTrackerProvider.exists)) {
      container.read(deviceDiscoveryTrackerProvider).dispose();
    }
    Future<void> guard(Future<void> Function() action) async {
      try {
        await action().timeout(const Duration(seconds: 5));
      } catch (e) {
        debugPrint('Desktop shutdown: $e');
      }
    }
    await Future.wait([
      guard(_snapshots.close),
      if (container != null && container.read(deviceShareServiceProvider.exists))
        guard(container.read(deviceShareServiceProvider).dispose),
      guard(IosControlGateway.closeHost),
    ]);
  }

  static Future<void> quit() => _exit ??= _quit();

  static Future<void> _quit() async {
    await shutdown();
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
    exit(0);
  }

  /// 隐藏到托盘时部分平台没有 Flutter hidden 事件，窗口入口也同步通知。
  static void setBackground(bool background) {
    final container = _providerContainer;
    if (_cleanup == null && container != null && container.read(deviceDiscoveryTrackerProvider.exists)) {
      container.read(deviceDiscoveryTrackerProvider).setBackground(background);
    }
  }

  /// 关联全局 Riverpod ProviderContainer 并实时同步 MCP 状态到系统托盘
  static void setProviderContainer(ProviderContainer container) {
    _providerContainer = container;
    container.read(adbReconnectProvider.notifier).bindEvents(HostNetworkService.events);
    HarmonyWirelessNotifier.attach(container, HostNetworkService.events);
    unawaited(_snapshots.start(container).catchError((Object error) {
      debugPrint('ADB snapshot bridge: $error');
    }));
    _lifecycle?.dispose();
    _lifecycle = AppLifecycleListener(
      onHide: () => setBackground(true),
      onShow: () => setBackground(false),
      onExitRequested: () async {
        await shutdown();
        return AppExitResponse.exit;
      },
    );
    container.listen<McpServerState>(mcpServerProvider, (previous, next) {
      if (_isMcpRunning != next.isRunning) {
        _isMcpRunning = next.isRunning;
        updateTrayMenu(_currentLangCode, isMcpRunning: _isMcpRunning);
      }
    });
    _isMcpRunning = container.read(mcpServerProvider).isRunning;
    updateTrayMenu(_currentLangCode, isMcpRunning: _isMcpRunning);
  }

  /// 初始化窗口管理器和系统托盘。
  static Future<void> initialize() async {
    if (kIsWeb || Platform.isAndroid || Platform.isIOS) return;

    WidgetsFlutterBinding.ensureInitialized();

    // 1. 初始化 window_manager
    await windowManager.ensureInitialized();
    windowManager.addListener(_windowListener);

    final windowOptions = WindowOptions(
      size: const Size(1100, 780),// 初始窗口大小
      minimumSize: const Size(700, 400), // 限制最小窗口尺寸
      center: true,
      backgroundColor: Colors.transparent,
      skipTaskbar: false,
      titleBarStyle: DesktopChromePolicy.current.mainTitleBarStyle, // 按宿主系统选择装饰
    );

    await windowManager.waitUntilReadyToShow(windowOptions, () async {
      await windowManager.setPreventClose(true); // 拦截关闭事件，最小化到托盘
    });

    // 2. 初始化 tray_manager (系统托盘)
    try {
      await trayManager.setIcon(
        Platform.isWindows ? 'assets/brand/app_icon.ico' : AppIcons.appTrayIcon,
        isTemplate: Platform.isMacOS,
        iconSize: 18,
      );

      String langCode = 'zh';
      try {
        final preferences = await SharedPreferences.getInstance();
        final savedCode = preferences.getString('settings.language');
        if (savedCode == 'en' || savedCode == 'zh') {
          langCode = savedCode!;
        }
      } catch (_) {}
      _currentLangCode = langCode;

      // Windows 与 macOS 支持托盘悬停提示；Linux 的 tray_manager 未实现 setToolTip。
      if (Platform.isWindows || Platform.isMacOS) {
        final appTitle = localizedValues[langCode]?['appTitle'] ?? 'AnyDeck';
        await trayManager.setToolTip(appTitle);
      }

      await updateTrayMenu(langCode, isMcpRunning: _isMcpRunning);
      trayManager.addListener(_trayListener);
    } catch (e) {
      debugPrint('Tray initialization failed: $e');
    }
  }

  /// 显示主窗口并获取焦点（在首帧渲染就绪后调用，消除启动黑屏）。
  static Future<void> showWindow() async {
    if (kIsWeb || Platform.isAndroid || Platform.isIOS) return;
    await windowManager.show();
    await windowManager.focus();
  }

  /// 左右键展开时再读取摄像头，避免后台轮询或在子菜单展开期间替换菜单项。
  static Future<void> _popUpTrayMenu() async {
    final container = _providerContainer;
    if (Platform.isMacOS && container != null) {
      final l10n = AppLocalizations(Locale(_currentLangCode));
      try {
        _cameraItems = await VirtualCameraTrayMenu(container, l10n)
            .items()
            .timeout(const Duration(seconds: 1));
      } catch (error) {
        // 原生通道超时也要保留显示窗口、退出等其他操作，不能继续使用旧的开关。
        _cameraItems = [
          MenuItem(label: l10n.t('virtualCameraFailed'), disabled: true),
        ];
        debugPrint('Tray camera status unavailable: $error');
      }
      await updateTrayMenu(_currentLangCode);
    }
    await trayManager.popUpContextMenu();
  }

  /// 动态更新托盘菜单语言与 MCP 运行状态。
  static Future<void> updateTrayMenu(String langCode, {bool? isMcpRunning}) async {
    if (kIsWeb || Platform.isAndroid || Platform.isIOS) return;

    if (isMcpRunning != null) {
      _isMcpRunning = isMcpRunning;
    }
    _currentLangCode = langCode;

    try {
      final showLabel = localizedValues[langCode]?['trayShowWindow'] ?? (langCode == 'en' ? 'Show Window' : '显示窗口');
      // 托盘使用当前退出组合键；清除绑定后只显示菜单名称。
      final rawExitLabel = localizedValues[langCode]?['trayExit'] ?? (langCode == 'en' ? 'Exit' : '退出');
      final preferences = await SharedPreferences.getInstance();
      final shortcut = WindowShortcutSettings.decode(preferences.getString(WindowShortcutSettings.preferenceKey))
          .bindingFor(WindowShortcut.quitApp).label();
      final exitLabel = shortcut.isEmpty ? rawExitLabel : '$rawExitLabel ($shortcut)';
      final consoleLabel = langCode == 'en' ? 'Console Window' : '控制台窗口';
      final mcpToggleLabel = _isMcpRunning
          ? (langCode == 'en' ? 'Stop MCP Service' : '停止 MCP 服务')
          : (langCode == 'en' ? 'Start MCP Service' : '启动 MCP 服务');

      final menuItems = [
        MenuItem(key: 'show_window', label: showLabel),
        MenuItem(key: 'open_console', label: consoleLabel),
        MenuItem.separator(),
        if (_cameraItems.isNotEmpty) ...[
          ..._cameraItems,
          MenuItem.separator(),
        ],
        MenuItem(key: 'toggle_mcp', label: mcpToggleLabel),
        MenuItem.separator(),
        MenuItem(key: 'exit_app', label: exitLabel),
      ];
      await trayManager.setContextMenu(Menu(items: menuItems));
    } catch (e) {
      debugPrint('Tray update failed: $e');
    }
  }

  /// 释放监听器。
  static void dispose() {
    if (kIsWeb || Platform.isAndroid || Platform.isIOS) return;
    trayManager.removeListener(_trayListener);
    windowManager.removeListener(_windowListener);
  }
}

class _AppTrayListener extends TrayListener {
  @override
  void onTrayIconMouseDown() async {
    if (Platform.isMacOS) {
      // macOS 状态栏规范：单击与右击均弹出托盘菜单
      await DesktopWindowManagerService._popUpTrayMenu();
    } else {
      // Windows/Linux 点击托盘图标显示并聚焦窗口
      await windowManager.show();
      await windowManager.focus();
    }
  }

  @override
  void onTrayIconRightMouseDown() async {
    // 右键托盘图标弹出上下文菜单
    await DesktopWindowManagerService._popUpTrayMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) async {
    if (menuItem.key == 'show_window') {
      await windowManager.show();
      await windowManager.focus();
    } else if (menuItem.key == 'open_console') {
      String langCode = 'zh';
      try {
        final preferences = await SharedPreferences.getInstance();
        final savedCode = preferences.getString('settings.language');
        if (savedCode == 'en' || savedCode == 'zh') {
          langCode = savedCode!;
        }
      } catch (_) {}
      await createAdbManageWindow(
        arguments: const {'type': 'console'},
        frame: const Offset(150, 150) & const Size(850, 550),
        title: langCode == 'en' ? 'Console' : '控制台',
      );
    } else if (menuItem.key == 'toggle_mcp') {
      final container = DesktopWindowManagerService._providerContainer;
      if (container != null) {
        final isRunning = container.read(mcpServerProvider).isRunning;
        final notifier = container.read(mcpServerProvider.notifier);
        if (isRunning) {
          await notifier.stopServer();
        } else {
          await notifier.startServer();
        }
      }
    } else if (menuItem.key == 'exit_app') {
      await DesktopWindowManagerService.quit();
    }
  }
}

class _AppWindowListener extends WindowListener {}
