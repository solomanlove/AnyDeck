import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/router/dashboard_route.dart';
import 'package:any_deck/app/settings/app_settings.dart';
import 'package:any_deck/app/settings/app_settings_controller.dart';
import 'package:any_deck/app/theme/app_theme.dart';
import 'package:any_deck/app/widget/app_toast.dart';
import 'package:any_deck/app/widget/recording_saved_notifications.dart';
import 'package:any_deck/core/adb/adb_environment_service.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/device_share/device_share_service.dart';
import 'package:any_deck/core/device_share/device_share_store.dart';
import 'package:any_deck/core/device_share/device_share_provider.dart';
import 'package:any_deck/core/airplay/airplay_server_service.dart';
import 'package:any_deck/core/airplay/airplay_server_state.dart';
import 'package:any_deck/core/harmony/hdc_service.dart';
import 'package:any_deck/core/ios/ios_command_service.dart';
import 'package:any_deck/core/ios/ios_connection_type.dart';
import 'package:any_deck/core/ios/ios_device_service.dart';
import 'package:any_deck/core/ios/ios_mirror_service.dart';
import 'package:any_deck/core/network/host_network_info.dart';
import 'package:any_deck/core/process/host_platform_service.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/core/providers/host_network_provider.dart';
import 'package:any_deck/core/scrcpy/host_recording_backend.dart';
import 'package:any_deck/features/dashboard_screen.dart';
import 'package:any_deck/features/devices/controller/quick_start_controller.dart';
import 'package:any_deck/core/environment/connection_environment_service.dart';
import 'package:any_deck/features/devices/controller/device_screen_preview_controller.dart';
import 'package:any_deck/features/devices/model/device_context_action.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fake_adb_service.dart';

const deviceMenuAndroid = RegisteredDevice(
  id: 'device-a',
  model: '设备甲',
  status: 'device',
  isOnline: true,
);
const deviceMenuTarget = RegisteredDevice(
  id: 'device-b',
  model: '设备乙',
  status: 'device',
  isOnline: true,
);
const deviceMenuOffline = RegisteredDevice(
  id: 'device-offline',
  model: '离线设备',
  status: 'offline',
  isOnline: false,
);
const deviceMenuHarmony = RegisteredDevice(
  id: 'harmony-device',
  model: '鸿蒙设备',
  status: 'device',
  isOnline: true,
  isHarmony: true,
);
const deviceMenuIos = RegisteredDevice(
  id: 'ios-device',
  model: 'iPhone',
  status: 'device',
  isOnline: true,
  isIos: true,
  iosConnectionTypes: {IosConnectionType.usb},
);
final deviceMenuImage = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]);

/// 通过动作值定位菜单，不依赖图标布局或中英文显示文案。
Finder deviceMenuAction(DeviceContextAction action) => find.byWidgetPredicate(
  (widget) => widget is PopupMenuItem<DeviceContextAction> && widget.value == action,
);

/// 截图后端均为测试桩，避免 Widget test 调用真实设备或系统剪贴板。
class DeviceMenuAdb extends FakeAdbService {
  final captures = <String>[];
  Completer<Uint8List>? gate;
  bool fail = false;

  @override
  Future<Uint8List> captureScreenshot(
    String deviceId, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    captures.add(deviceId);
    if (fail) throw StateError('capture failed');
    return gate?.future ?? deviceMenuImage;
  }
}

class DeviceMenuHdc extends HdcService {
  DeviceMenuHdc() : super(executable: 'hdc');
  final captures = <String>[];

  @override
  Future<Uint8List> captureScreenshot(
    String deviceId, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    captures.add(deviceId);
    return deviceMenuImage;
  }
}

class DeviceMenuIosCommands extends IosCommandService {
  DeviceMenuIosCommands() : super(executable: 'ios');
  final captures = <String>[];

  @override
  Future<Uint8List> captureScreenshot(String udid) async {
    captures.add(udid);
    return deviceMenuImage;
  }
}

class DeviceMenuHost extends HostPlatformService {
  DeviceMenuHost(this.directory);
  final Directory directory;
  final copied = Completer<void>();
  final savedFor = <String>[];
  Uint8List? clipboard;
  String? savePath;

  @override
  String generateScreenshotPath(String configuredPath, String deviceId) {
    savedFor.add(deviceId);
    return savePath = '${directory.path}/capture_${savedFor.length}.png';
  }

  @override
  Future<bool> copyImageToClipboard(Uint8List bytes) async {
    clipboard = bytes;
    if (!copied.isCompleted) copied.complete();
    return true;
  }
}

class DeviceMenuRegistry extends DeviceRegistryNotifier {
  DeviceMenuRegistry(this.devices);
  final List<RegisteredDevice> devices;

  @override
  List<RegisteredDevice> build() => devices;

  /// 勾选仅发布测试设备集合，避免空发现结果覆盖虚构设备。
  @override
  void toggleCheck(String id) => state = [
    for (final device in state)
      device.id == id
          ? device.copyWith(isChecked: !device.isChecked)
          : device,
  ];

  void disconnect(String id) => state = [
    for (final device in state)
      device.id == id
          ? device.copyWith(isOnline: false, status: 'offline')
          : device,
  ];

  void remove(String id) =>
      state = state.where((device) => device.id != id).toList();
}

class _Selection extends SelectedDeviceNotifier {
  @override
  DiscoveredDevice? build() => null;
}

class _Tab extends ToolTabNotifier {
  @override
  int build() => -1;
}

class _HostNetwork extends HostNetworkNotifier {
  _HostNetwork(this.info);
  final HostNetworkInfo info;
  @override
  Future<HostNetworkInfo> build() async => info;
}

class _IosDiscovery extends IosDeviceService {
  @override
  Future<List<DiscoveredDevice>> listDevices() async => [];
}

class _AirPlay extends AirPlayServerNotifier {
  _AirPlay(this.session);
  final AirPlaySessionData? session;

  @override
  AirPlaySessionData? build() => session;
}

class _ReadyAdb extends AdbEnvironmentNotifier {
  @override
  AdbEnvironmentInfo build() =>
      const AdbEnvironmentInfo(status: AdbEnvironmentStatus.ready);

  @override
  Future<void> checkAndPromptIfNeeded(BuildContext context) async {}
}

/// 截图仅需要保存目录，不启动全局设置的原生广播和开机启动探测。
class _Settings extends AppSettingsController {
  _Settings(this.path);
  final String path;

  @override
  // 设备共享测试只验证本地交互，避免首页更新检查启动系统代理查询。
  AppSettings build() =>
      AppSettings(screenshotSavePath: path, automaticUpdates: false);
}

/// 菜单测试只记录显式截图；设备墙自动采集由工作区集成测试单独覆盖。
/// 保留真实 capture 实现，只有卡片可见性不触发自动请求。
class _ManualPreviewController extends DeviceScreenPreviewController {
  _ManualPreviewController(super.deviceId);

  @override
  void setVisible(bool visible) {}
}

/// 装配真实设备列表，用简化的目标 Route 验证跳转参数，避免启动终端等后台任务。
class DeviceMenuFixture {
  DeviceMenuFixture(
    this.container,
    this.router,
    this.adb,
    this.hdc,
    this.ios,
    this.host,
  );
  final ProviderContainer container;
  final GoRouter router;
  final DeviceMenuAdb adb;
  final DeviceMenuHdc hdc;
  final DeviceMenuIosCommands ios;
  final DeviceMenuHost host;

  DeviceMenuRegistry get registry =>
      container.read(deviceRegistryProvider.notifier) as DeviceMenuRegistry;

  /// 设备墙和列表使用相同更多菜单；只操作当前已挂载的设备条目。
  Future<void> openMenu(WidgetTester tester, RegisteredDevice device) async {
    final row = find.byKey(ValueKey('device-row-${device.id}'));
    final target = row.evaluate().isNotEmpty
        ? row : find.byKey(ValueKey('device-wall-${device.id}'));
    await tester.tap(find.descendant(of: target, matching: find.byType(IconButton)));
    await tester.pumpAndSettle();
  }

  Future<void> closeMenu(WidgetTester tester) async {
    Navigator.of(tester.element(find.byType(PopupMenuItem<DeviceContextAction>).first)).pop();
    await tester.pumpAndSettle();
  }

  Future<void> waitForSavedScreenshot(WidgetTester tester) async {
    // 交替推进真实文件 IO 和 Widget 微任务，避免在 FakeAsync 中等待自身。
    for (var i = 0; i < 100 && !host.copied.isCompleted; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    expect(host.copied.isCompleted, isTrue, reason: '截图应完成写盘与剪贴板同步');
    await tester.pumpAndSettle();
  }
}

Future<void> withDeviceMenu(
  WidgetTester tester,
  Future<void> Function(DeviceMenuFixture fixture) verify, {
  List<RegisteredDevice> devices = const [
    deviceMenuAndroid,
    deviceMenuTarget,
    deviceMenuOffline,
    deviceMenuHarmony,
    deviceMenuIos,
  ],
  Stream<List<DiscoveredDevice>>? discoveryStream,
  AirPlaySessionData? airplay,
  String language = 'zh',
  Brightness brightness = Brightness.light,
  AppThemeColor themeColor = AppThemeColor.green,
  DeviceShareService? sharing,
  DeviceMenuAdb? adbService,
  DeviceMenuHdc? hdcService,
  HostPlatformService? hostPlatform,
  HostRecordingBackend Function(String, String)? hostRecordingFactory,
  Map<String, Object>? quickStartPrefs,
  ConnectionEnvironmentNotifier Function()? environment,
  AdbEnvironmentNotifier Function()? adbEnvironment,
  bool enableAutomaticPreviews = false,
  Size windowSize = const Size(1200, 900),
  HostNetworkInfo network = const HostNetworkInfo(),
}) async {
  tester.view.physicalSize = windowSize;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(quickStartPrefs ?? {});
  final preferences = quickStartPrefs == null ? null : await SharedPreferences.getInstance();
  final directory = Directory.systemTemp.createTempSync('anydeck-device-menu-');
  final adb = adbService ?? DeviceMenuAdb();
  final hdc = hdcService ?? DeviceMenuHdc();
  final ios = DeviceMenuIosCommands();
  final host = DeviceMenuHost(directory);
  final shareService = sharing ?? DeviceShareService(adb, store: MemoryDeviceShareStore());
  final container = ProviderContainer(
    overrides: [
      deviceShareServiceProvider.overrideWithValue(shareService),
      adbServiceProvider.overrideWithValue(adb),
      hdcServiceProvider.overrideWithValue(hdc),
      iosCommandServiceProvider.overrideWithValue(ios),
      hostPlatformServiceProvider.overrideWithValue(hostPlatform ?? host),
      if (hostRecordingFactory != null)
        hostRecordingFactoryProvider.overrideWithValue(hostRecordingFactory),
      appSettingsProvider.overrideWith(() => _Settings(directory.path)),
      iosDeviceServiceProvider.overrideWithValue(_IosDiscovery()),
      discoveredDevicesProvider.overrideWith(
        (ref) => discoveryStream ?? Stream.value(<DiscoveredDevice>[]),
      ),
      deviceRegistryProvider.overrideWith(() => DeviceMenuRegistry(devices)),
      runningEmulatorCountsProvider.overrideWithValue(noRunningEmulators),
      selectedDeviceProvider.overrideWith(_Selection.new),
      selectedToolTabProvider.overrideWith(_Tab.new),
      hostNetworkProvider.overrideWith(() => _HostNetwork(network)),
      if (preferences != null)
        quickStartProvider.overrideWith(() => QuickStartController(preferences)),
      if (environment != null) connectionEnvironmentProvider.overrideWith(environment),
      adbEnvironmentProvider.overrideWith(adbEnvironment ?? _ReadyAdb.new),
      airplaySessionProvider.overrideWith(() => _AirPlay(airplay)),
      emulatorListProvider.overrideWith((ref) async => []),
      emulatorConnectionsProvider.overrideWith((ref) async => {}),
      if (!enableAutomaticPreviews)
        for (final device in devices)
          deviceScreenPreviewProvider(device.id).overrideWith(
            () => _ManualPreviewController(device.id),
          ),
    ],
  );
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', redirect: (context, state) => '/devices'),
      GoRoute(
        path: '/devices',
        builder: (context, state) =>
            const DashboardScreen(route: DashboardRouteState.devices()),
      ),
      GoRoute(
        path: '/receivers',
        name: AppRouteNames.receivers,
        builder: (context, state) => const Scaffold(body: SizedBox.shrink()),
      ),
      GoRoute(
        path: '/devices/:deviceId/:tool',
        name: AppRouteNames.deviceTool,
        builder: (context, state) => const Scaffold(body: SizedBox.shrink()),
      ),
    ],
  );
  try {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          builder: (_, child) => RecordingSavedNotifications(child: child!),
          locale: Locale(language),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizationsDelegate(),
            ...GlobalMaterialLocalizations.delegates,
          ],
          theme: buildAppTheme(brightness, themeColor: themeColor),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await verify(DeviceMenuFixture(container, router, adb, hdc, ios, host));
  } finally {
    AppToast.dismiss();
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    if (sharing == null) await shareService.dispose();
    router.dispose();
    await tester.pumpAndSettle();
    directory.deleteSync(recursive: true);
  }
}
