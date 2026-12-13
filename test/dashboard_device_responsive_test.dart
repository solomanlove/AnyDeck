import 'dart:async';

import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/router/app_router.dart';
import 'package:any_deck/app/settings/app_settings_controller.dart';
import 'package:any_deck/app/settings/desktop_autostart_service.dart';
import 'package:any_deck/app/theme/app_theme.dart';
import 'package:any_deck/core/adb/adb_environment_service.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/device_info/device_overview.dart';
import 'package:any_deck/core/device_share/device_share_provider.dart';
import 'package:any_deck/core/device_share/device_share_service.dart';
import 'package:any_deck/core/emulator/emulator_ide_providers.dart';
import 'package:any_deck/core/emulator/emulator_process.dart';
import 'package:any_deck/core/emulator/emulator_service.dart';
import 'package:any_deck/core/ios/ios_device_service.dart';
import 'package:any_deck/core/ios/ios_mirror_service.dart';
import 'package:any_deck/core/network/host_network_info.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/core/providers/host_network_provider.dart';
import 'package:any_deck/core/receiver/receiver_identity.dart';
import 'package:any_deck/features/devices/widgets/device_list_filters.dart';
import 'package:any_deck/features/devices/widgets/device_wall_card.dart';
import 'package:any_deck/features/widgets/dashboard_header_bar.dart';
import 'package:any_deck/features/dashboard_screen.dart';
import 'package:any_deck/features/overview/settings/autostart_setting_control.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_adb_service.dart';
import 'support/dashboard_surface_expectations.dart';

part 'dashboard_device_emulator_cases.dart';

/// 在完整主窗口内验证断点，避免以局部容器宽度代替整窗宽度。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const windows = MethodChannel('mixin.one/desktop_multi_window');
  setUp(
    () => messenger.setMockMethodCallHandler(
      windows,
      (call) async => call.method == 'getAllWindows' ? <Object>[] : null,
    ),
  );
  tearDown(() => messenger.setMockMethodCallHandler(windows, null));

  for (final width in [1200.0, 730.0, 650.0, 490.0, 320.0]) {
    testWidgets('${width.toInt()}px 设备墙与列表遵循原型断点且不横向溢出', (tester) async {
      tester.view.physicalSize = Size(width, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pumpDashboard(tester);
      expect(tester.takeException(), isNull);
      final footer = tester.getRect(find.byKey(const Key('hostNetworkFooter')));
      final filters = tester.getRect(find.byType(DeviceListFilters));
      // 用实际滚动视口与状态栏的两个交点，同时校验左右和底部边界。
      void expectViewportEdges(Finder item) {
        final viewport = find.ancestor(
          of: item,
          matching: find.byType(Viewport),
        ).first;
        expect(tester.getBottomLeft(viewport), footer.topLeft);
        expect(tester.getBottomRight(viewport), footer.topRight);
      }
      if (width == 1200) {
        // 设备管理复用一级页面标题栏，避免单独调整后间距再次偏离。
        final bar = tester.widget<DashboardHeaderBar>(
          find.byKey(const Key('deviceManagementHeader')),
        );
        expect(bar.padding, const EdgeInsets.symmetric(horizontal: 28));
        expect(tester.getSize(find.byWidget(bar)).height, 72);
      }
      final padding = width <= 490
          ? 8
          : width <= 650
          ? 12
          : 16;
      expect(filters.left, footer.left + padding);
      expect(filters.right, footer.right - padding);
      final wall = tester.widget<ListView>(find.byKey(const Key('deviceWall')));
      expect(wall.padding?.resolve(TextDirection.ltr).bottom ?? 0, 0);
      final alphaCard = find.byKey(const ValueKey('device-wall-responsive-alpha'));
      expectViewportEdges(alphaCard);
      final alpha = tester.getRect(alphaCard);
      final beta = tester.getRect(
        find.byKey(const ValueKey('device-wall-responsive-beta')),
      );
      if (width <= 490) {
        expect(alpha.top, closeTo(beta.top, .1));
        expect(beta.left - alpha.right, closeTo(4, .1));
        expect(beta.right, closeTo(footer.right, .1));
      }
      expect(alpha.left, footer.left);
      expect(beta.right, lessThanOrEqualTo(width));
      expect(tester.widget<DeviceWallCard>(alphaCard).ipAddress, '192.168.1.219');

      await tester.tap(find.byKey(const Key('deviceView-list')));
      await tester.pumpAndSettle();
      final tableHeader = find.byKey(const Key('deviceTableHeader'));
      expect(tableHeader, width <= 490 ? findsNothing : findsOneWidget);
      expect(
        find.byKey(const ValueKey('device-system-inline-responsive-alpha')),
        width <= 730 ? findsOneWidget : findsNothing,
      );
      expect(
        find.byKey(const ValueKey('device-system-column-responsive-alpha')),
        width > 730 ? findsOneWidget : findsNothing,
      );
      expect(
        find.byKey(const ValueKey('device-status-column-responsive-alpha')),
        width > 490 ? findsOneWidget : findsNothing,
      );
      expect(
        find.byKey(const ValueKey('device-status-inline-responsive-alpha')),
        width <= 490 ? findsOneWidget : findsNothing,
      );
      if (width > 490) {
        final header = tester.getRect(tableHeader);
        expect(header.left, footer.left);
        expect(header.right, footer.right);
        final status = tester.getSize(
          find.byKey(const ValueKey('device-status-column-responsive-alpha')),
        );
        expect(status.width, 80);
      }
      expect(find.text('192.168.1.219'), findsOneWidget);
      final alphaRow = find.byKey(const ValueKey('device-row-responsive-alpha'));
      expectViewportEdges(alphaRow);
      final row = tester.getRect(alphaRow);
      if (width > 730) expect(row.height, lessThanOrEqualTo(64));
      expect(row.left, footer.left);
      expect(row.right, footer.right);
      expect(tester.takeException(), isNull);
    });
  }

  for (final language in ['zh', 'en']) {
    testWidgets('macOS $language 窄窗下设备标题避让侧栏开关', (tester) async {
      const notifications = MethodChannel('any_deck/notifications');
      messenger.setMockMethodCallHandler(
        notifications,
        (call) async => call.method == 'ready' ? [] : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(notifications, null));
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = const Size(650, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pumpDashboard(tester, language: language);
      final l10n = AppLocalizations(Locale(language));
      final hide = find.byTooltip(l10n.t('hideSidebar'));
      final show = find.byTooltip(l10n.t('showSidebar'));
      for (final width in [650.0, 491.0, 490.0, 320.0]) {
        tester.view.physicalSize = Size(width, 1000);
        await tester.pumpAndSettle();
        for (final toggle in [hide, show]) {
          final control = tester.getRect(toggle);
          final title = tester.getRect(find.byType(DashboardHeaderTitle));
          expect(control.overlaps(title), isFalse);
          expect(title.width, greaterThan(0));
          await tester.tap(toggle);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      }
      debugDefaultTargetPlatformOverride = null;
    });

    for (final brightness in Brightness.values) {
      testWidgets('$language ${brightness.name} 设备与设置标题栏切换时对齐一致', (
        tester,
      ) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        tester.view.physicalSize = const Size(1200, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final container = await _pumpDashboard(
          tester,
          language: language,
          brightness: brightness,
        );
        // 在动画中途反向切换，按钮位置和工作区内容应保持稳定。
        final hide = find.byTooltip(language == 'zh' ? '隐藏侧边栏' : 'Hide Sidebar');
        final show = find.byTooltip(language == 'zh' ? '显示侧边栏' : 'Show Sidebar');
        final header = find.byType(DashboardHeaderBar);
        final initialHeader = tester.getRect(header);
        final headerTitle = find.byType(DashboardHeaderTitle);
        final initialTitle = tester.getRect(headerTitle);
        await tester.tap(hide);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.getTopLeft(show), const Offset(80, 4));
        expect(tester.getRect(header).left, lessThan(initialHeader.left));
        expect(tester.getRect(headerTitle).top, initialTitle.top);
        expect(
          tester.getRect(headerTitle).left,
          greaterThan(tester.getRect(show).right),
        );
        await tester.tap(show);
        await tester.pumpAndSettle();
        expect(tester.getRect(header), initialHeader);
        // 完全隐藏后标题和窗口按钮共用一行，内容不再下移。
        await tester.tap(hide);
        await tester.pumpAndSettle();
        final hiddenTitle = tester.getRect(headerTitle);
        expect(tester.getRect(header).topLeft, Offset.zero);
        expect(tester.getRect(header).height, initialHeader.height);
        expect(hiddenTitle.left - tester.getRect(show).right, 16);
        expect(hiddenTitle.top, initialTitle.top);
        await tester.tap(show);
        await tester.pumpAndSettle();
        expect(tester.getRect(headerTitle), initialTitle);
        expect(tester.takeException(), isNull);
        // 侧栏保持原应用主题，设备页局部中性主题只作用于右侧。
        expect(
          Theme.of(tester.element(find.byType(PrimaryRail))).colorScheme,
          buildAppTheme(brightness).colorScheme,
        );
        await expectDashboardSurfaceSeparation(tester);
        final bar = find.byType(DashboardHeaderBar);
        final title = find.descendant(
          of: find.byType(DashboardHeaderTitle),
          matching: find.byType(Text),
        );
        final deviceBar = tester.getRect(bar);
        final deviceTitle = tester.getRect(title.first);
        final deviceSubtitle = tester.getRect(title.last);
        final refreshButton = find.byKey(const Key('deviceRefreshButton'));
        final refresh = tester.getRect(refreshButton);
        final button = tester.widget<OutlinedButton>(refreshButton);
        final scheme = Theme.of(tester.element(refreshButton)).colorScheme;
        final label = find.descendant(
          of: refreshButton,
          matching: find.text(AppLocalizations(Locale(language)).t('refresh')),
        );
        expect(label, findsOneWidget);
        expect(button.style!.foregroundColor!.resolve({}), scheme.onSurface);
        expect(button.style!.backgroundColor!.resolve({}), scheme.surface);
        expect(
          button.style!.side!.resolve({}),
          BorderSide(color: scheme.outlineVariant),
        );
        expect(
          button.style!.shape!.resolve({}),
          const RoundedRectangleBorder(
            borderRadius: AppThemeSizes.radiusLarge,
          ),
        );
        final icon = find.descendant(
          of: refreshButton,
          matching: find.byType(Icon),
        );
        expect(tester.getRect(icon).right, lessThan(tester.getRect(label).left));
        final connect = tester.getRect(
          find.byKey(const Key('deviceConnectionButton')),
        );
        expect(deviceTitle.left - deviceBar.left, 28);
        expect(deviceBar.right - connect.right, 28);
        expect(connect.left - refresh.right, 8);
        expect(connect.center.dy, closeTo(deviceBar.center.dy, .5));
        expect(refresh.center.dy, connect.center.dy);

        container.read(appRouterProvider).go('/settings');
        await tester.pumpAndSettle();
        await expectDashboardSurfaceSeparation(tester);
        expect(tester.getRect(bar), deviceBar);
        expect(tester.getTopLeft(title.first), deviceTitle.topLeft);
        expect(tester.getTopLeft(title.last), deviceSubtitle.topLeft);
        await tester.tap(find.byKey(const Key('settings-nav-mirroring')));
        await tester.pumpAndSettle();
        // 设置正文占满右侧工作区，滚动视口的右下角应与状态栏右上角重合。
        expect(
          tester.getBottomRight(
            find.byKey(const Key('settings-content-mirroring')),
          ),
          tester.getTopRight(find.byKey(const Key('hostNetworkFooter'))),
        );
        container.read(appRouterProvider).go('/emulators');
        await tester.pumpAndSettle();
        await expectDashboardSurfaceSeparation(tester);
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final language in ['zh', 'en']) {
    for (final brightness in Brightness.values) {
      testWidgets('320px $language 放大字体列表在${brightness.name}主题保持可用', (tester) async {
        tester.view.physicalSize = const Size(320, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await _pumpDashboard(
          tester,
          language: language,
          brightness: brightness,
          textScale: 1.6,
        );
        await tester.tap(find.byKey(const Key('deviceView-list')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('deviceTableHeader')), findsNothing);
        expect(
          find.byKey(const ValueKey('device-status-inline-responsive-alpha')),
          findsOneWidget,
        );
        expect(
          find.text(AppLocalizations(Locale(language)).t('deviceWorkspaceReconnect')),
          findsOneWidget,
        );
        // 大字号下标题允许省略，但刷新与连接入口仍须有界且可打开菜单。
        final bar = tester.getRect(find.byType(DashboardHeaderBar));
        final connect = tester.getRect(
          find.byKey(const Key('deviceConnectionButton')),
        );
        final title = tester.getRect(find.byType(DashboardHeaderTitle));
        final refreshButton = find.byKey(const Key('deviceRefreshButton'));
        final refresh = tester.getRect(refreshButton);
        expect(tester.widget<OutlinedButton>(refreshButton).onPressed, isNotNull);
        expect(
          find.descendant(of: refreshButton, matching: find.byType(Text)),
          findsNothing,
        );
        expect(
          find.byTooltip(AppLocalizations(Locale(language)).t('refreshDevices')),
          findsOneWidget,
        );
        expect(title.top, greaterThanOrEqualTo(bar.top + 32));
        expect(refresh.top, greaterThanOrEqualTo(bar.top + 32));
        expect(connect.top, greaterThanOrEqualTo(bar.top + 32));
        expect(title.right, lessThanOrEqualTo(refresh.left));
        expect(refresh.right, lessThanOrEqualTo(connect.left));
        expect(connect.right, lessThanOrEqualTo(bar.right));
        expect(connect.bottom, lessThanOrEqualTo(bar.bottom));
        await tester.tap(find.byKey(const Key('deviceConnectionButton')));
        await tester.pump(kDoubleTapTimeout);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('deviceConnection-pair')), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }

  _testDeviceEmulatorActions();

  testWidgets('批量模式禁用设备墙右键，清除空结果保留视图和已选设备', (tester) async {
    tester.view.physicalSize = const Size(1200, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = await _pumpDashboard(tester);
    await tester.tap(find.byKey(const Key('deviceBatchManage')));
    await tester.pumpAndSettle();
    final alpha = find.byKey(const ValueKey('device-wall-responsive-alpha'));
    final card = tester.widget<DeviceWallCard>(alpha);
    expect(card.onSecondaryTapDown, isNull);
    await tester.tap(
      find.descendant(of: alpha, matching: find.byType(Checkbox)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('deviceFilter-offline')));
    await tester.enterText(
      find.byKey(const Key('deviceListSearch')),
      'not-present',
    );
    await tester.pumpAndSettle();
    expect(find.byType(DeviceWallCard), findsNothing);
    await tester.tap(find.byKey(const Key('deviceResetFilters')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('deviceListSearch')))
          .controller!
          .text,
      isEmpty,
    );
    expect(find.byKey(const Key('deviceWall')), findsOneWidget);
    expect(find.byType(DeviceWallCard), findsNWidgets(2));
    expect(tester.widget<DeviceWallCard>(alpha).batchMode, isTrue);
    expect(tester.widget<DeviceWallCard>(alpha).selected, isTrue);
    expect(container.read(deviceRegistryProvider).first.isChecked, isTrue);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('deviceListSearch')))
          .controller!
          .text,
      isEmpty,
    );
    expect(find.byType(Checkbox), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });
}

class _Registry extends DeviceRegistryNotifier {
  void setEmulator({
    String? avdName,
    bool confirmed = false,
    bool online = false,
  }) {
    state = [
      ...state.where((device) => device.id != 'emulator-5554'),
      RegisteredDevice(
        id: 'emulator-5554',
        model: 'Android Emulator',
        status: online ? 'device' : 'offline',
        isOnline: online,
        emulatorAvdName: avdName,
        emulatorAvdConfirmed: confirmed,
      ),
    ];
  }

  @override
  void toggleCheck(String id) {
    state = state
        .map(
          (device) => device.id == id
              ? device.copyWith(isChecked: !device.isChecked)
              : device,
        )
        .toList();
  }

  @override
  List<RegisteredDevice> build() => const [
    RegisteredDevice(
      id: 'responsive-alpha',
      serial: 'responsive-alpha',
      model: 'Alpha Phone',
      androidVersion: 'Android 15',
      status: 'device',
      isOnline: true,
      ipAddress: '192.168.1.31',
    ),
    RegisteredDevice(
      id: 'responsive-beta',
      serial: 'responsive-beta',
      model: 'Beta Phone',
      androidVersion: 'Android 13',
      status: 'offline',
      isOnline: false,
      ipAddress: '192.168.1.32',
    ),
  ];
}

class _HostNetwork extends HostNetworkNotifier {
  @override
  Future<HostNetworkInfo> build() async => const HostNetworkInfo(
    wifiStatus: HostWifiStatus.connected,
    ssid: 'AnyDeck-QA',
    address: HostNetworkAddress('en0', '192.168.1.100'),
    isWifiAddress: true,
  );
}

class _Ios extends IosDeviceService {
  @override
  Future<List<DiscoveredDevice>> listDevices() async => [];
}

class _ReadyAdb extends AdbEnvironmentNotifier {
  @override
  AdbEnvironmentInfo build() =>
      const AdbEnvironmentInfo(status: AdbEnvironmentStatus.ready);
  @override
  Future<void> checkAndPromptIfNeeded(BuildContext context) async {}
}

Future<ProviderContainer> _pumpDashboard(
  WidgetTester tester, {
  String language = 'zh',
  Brightness brightness = Brightness.light,
  double textScale = 1,
  EmulatorService? emulatorService,
  Map<String, DiscoveredDevice> Function()? emulatorConnections,
  List<DiscoveredDevice> discovered = const [],
}) async {
  SharedPreferences.setMockInitialValues({});
  // 像素采样进入真实异步，使用内存共享服务隔离磁盘与 UDP 初始化。
  final adb = FakeAdbService();
  final sharing = DeviceShareService(adb);
  final container = ProviderContainer(
    overrides: [
      receiverIdentityProvider.overrideWith(
        (ref) async => const ReceiverIdentity(
          uuid: '00000000-0000-4000-8000-000000000000',
          computerName: 'AnyDeck QA',
        ),
      ),
      adbServiceProvider.overrideWithValue(adb),
      deviceShareServiceProvider.overrideWithValue(sharing),
      iosDeviceServiceProvider.overrideWithValue(_Ios()),
      discoveredDevicesProvider.overrideWith((ref) => Stream.value(discovered)),
      deviceRegistryProvider.overrideWith(_Registry.new),
      runningEmulatorCountsProvider.overrideWithValue(noRunningEmulators),
      for (final id in ['responsive-alpha', 'responsive-beta'])
        cachedDeviceOverviewProvider(id).overrideWith(
          (ref) async => DeviceOverview.fromJson({
            'name': id.endsWith('alpha') ? 'Alpha Phone' : 'Beta Phone',
            'brand': 'Android',
            'ipAddress': id.endsWith('alpha')
                ? '192.168.1.219'
                : '192.168.1.220',
          }),
        ),
      hostNetworkProvider.overrideWith(_HostNetwork.new),
      adbEnvironmentProvider.overrideWith(_ReadyAdb.new),
      autoStartStatusProvider.overrideWith(
        (ref) async => DesktopAutoStartStatus.disabled,
      ),
      emulatorListProvider.overrideWith((ref) async => []),
      // 固定空态的 IDE 探测结果，避免 widget test 等待宿主文件系统和 Spotlight。
      androidStudioAppPathProvider.overrideWith((ref) async => null),
      if (emulatorService != null)
        emulatorServiceProvider.overrideWithValue(emulatorService),
      emulatorConnectionsProvider.overrideWith(
        (ref) async => emulatorConnections?.call() ?? {},
      ),
    ],
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await sharing.dispose();
    await tester.pumpAndSettle();
  });
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: container.read(appRouterProvider),
        locale: Locale(language),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizationsDelegate(),
          ...GlobalMaterialLocalizations.delegates,
        ],
        theme: buildAppTheme(brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}
