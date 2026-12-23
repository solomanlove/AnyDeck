import 'dart:io';

import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/router/app_router.dart';
import 'package:any_deck/app/router/dashboard_route.dart';
import 'package:any_deck/app/theme/app_theme.dart';
import 'package:any_deck/app/widget/app_navigation_item.dart';
import 'package:any_deck/app/settings/app_settings_controller.dart';
import 'package:any_deck/app/settings/desktop_autostart_service.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/device_info/device_overview.dart';
import 'package:any_deck/core/adb/adb_environment_service.dart';
import 'package:any_deck/core/apps/adb_package.dart';
import 'package:any_deck/core/network/host_network_info.dart';
import 'package:any_deck/core/ios/ios_device_service.dart';
import 'package:any_deck/core/ios/ios_mirror_service.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/core/providers/host_network_provider.dart';
import 'package:any_deck/features/dashboard_screen.dart';
import 'package:any_deck/features/overview/controller/dashboard_sidebar_controller.dart';
import 'package:any_deck/features/overview/settings/settings_item.dart';
import 'package:any_deck/features/overview/settings/settings_workspace.dart';
import 'package:any_deck/features/overview/settings/autostart_setting_control.dart';
import 'package:any_deck/features/overview/widget/keyboard_shortcut_settings.dart';
import 'package:any_deck/features/overview/widget/system_versions_page.dart';
import 'package:any_deck/features/webview/in_app_webview_widget.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_adb_service.dart';
import 'support/popup_menu_ink_expectations.dart';
import 'support/settings_selector_expectations.dart';

/// 两类快捷键标题必须各显示一次且位于内容控件（Card 内）之外。
void _expectShortcutSections(WidgetTester tester, String language) {
  final l10n = AppLocalizations(Locale(language));
  final content = find.byKey(const ValueKey('settings-content-shortcuts'));
  expect(
    find.descendant(
      of: content,
      matching: find.text(l10n.t('keyboardShortcuts')),
    ),
    findsNothing,
  );
  expect(
    find.descendant(
      of: content,
      matching: find.byType(KeyboardShortcutSettings),
    ),
    findsNWidgets(2),
  );
  for (final key in ['shortcutGeneral', 'shortcutMirroring']) {
    final title = find.descendant(
      of: content,
      matching: find.text(l10n.t(key)),
    );
    expect(title, findsOneWidget);
    expect(
      find.ancestor(of: title, matching: find.byType(KeyboardShortcutSettings)),
      findsNothing,
    );
  }
}

const _device = DiscoveredDevice(
  id: 'navigation-test',
  status: 'device',
  model: 'Pixel',
);

/// 固定设备、应用和主机网络，验证真实 Dashboard 而不执行任何设备命令。
class _Registry extends DeviceRegistryNotifier {
  @override
  List<RegisteredDevice> build() => [
    RegisteredDevice(
      id: _device.id,
      serial: _device.id,
      status: 'device',
      isOnline: true,
      remark: 'QA phone',
    ),
  ];
}

class _SelectedDevice extends SelectedDeviceNotifier {
  @override
  DiscoveredDevice? build() => _device;
}

class _Tab extends ToolTabNotifier {
  @override
  int build() => 2;
}

class _Packages extends PackagesNotifier {
  _Packages() : super(_device.id);

  @override
  AsyncValue<List<AdbPackage>> build() => const AsyncData([]);
}

class _HostNetwork extends HostNetworkNotifier {
  @override
  Future<HostNetworkInfo> build() async => const HostNetworkInfo();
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

/// 帮助中心测试仅检查页面导航与 WebView 请求，不启动原生浏览器。
class _TestWebViewPlatform extends InAppWebViewPlatform {
  @override
  PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(
    PlatformInAppWebViewWidgetCreationParams params,
  ) => _TestWebView(params);
}

class _TestWebView extends PlatformInAppWebViewWidget {
  _TestWebView(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.expand();

  @override
  T controllerFromPlatform<T>(PlatformInAppWebViewController controller) =>
      InAppWebViewController.fromPlatform(platform: controller) as T;

  @override
  void dispose() {}
}

void main() {
  final settingsCategories = SettingsCategory.values.where(
    (category) => Platform.isMacOS || category != SettingsCategory.desktopExtensions,
  ).toSet();
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    InAppWebViewPlatform.instance = _TestWebViewPlatform();
  });

  // 本测试没有真实子窗口，设置广播直接返回空列表，避免原生调用遗留超时 Timer。
  const windows = MethodChannel('mixin.one/desktop_multi_window');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(() {
    messenger.setMockMethodCallHandler(
      windows,
      (call) async => call.method == 'getAllWindows' ? <Object>[] : null,
    );
  });
  tearDown(() => messenger.setMockMethodCallHandler(windows, null));

  test('侧栏默认显示，连续切换后新容器恢复最后一次选择', () async {
    SharedPreferences.setMockInitialValues({});
    final first = ProviderContainer();
    addTearDown(first.dispose);
    final controller = first.read(sidebarVisibleProvider.notifier);
    await controller.restore();
    expect(first.read(sidebarVisibleProvider), isTrue);
    await Future.wait([
      controller.toggle(),
      controller.toggle(),
      controller.toggle(),
    ]);
    final second = ProviderContainer();
    addTearDown(second.dispose);
    await second.read(sidebarVisibleProvider.notifier).restore();
    expect(second.read(sidebarVisibleProvider), isFalse);
  });

  testWidgets('底部控制台不改变设备上下文，系统版本导航与设备选择同步', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [
        adbServiceProvider.overrideWithValue(FakeAdbService()),
        iosDeviceServiceProvider.overrideWithValue(_Ios()),
        discoveredDevicesProvider.overrideWith((ref) => Stream.value(<DiscoveredDevice>[])),
        deviceRegistryProvider.overrideWith(_Registry.new),
        runningEmulatorCountsProvider.overrideWithValue(noRunningEmulators),
        cachedDeviceOverviewProvider(_device.id).overrideWith((ref) async =>
            DeviceOverview.fromJson({'name': 'Market Phone'})),
        selectedDeviceProvider.overrideWith(_SelectedDevice.new),
        selectedToolTabProvider.overrideWith(_Tab.new),
        autoStartStatusProvider.overrideWith(
          (ref) async => DesktopAutoStartStatus.disabled,
        ),
        packagesProvider(_device.id).overrideWith(_Packages.new),
        hostNetworkProvider.overrideWith(_HostNetwork.new),
        adbEnvironmentProvider.overrideWith(_ReadyAdb.new),
        emulatorListProvider.overrideWith((ref) async => []),
        emulatorConnectionsProvider.overrideWith((ref) async => {}),
      ],
    );
    var disposed = false;
    addTearDown(() {
      if (!disposed) container.dispose();
    });
    final router = container.read(appRouterProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizationsDelegate(),
            ...GlobalMaterialLocalizations.delegates,
          ],
          theme: buildAppTheme(Brightness.light),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      router.routeInformationProvider.value.uri.path,
      '/devices/navigation-test/apps',
    );
    final selected = container.read(selectedDeviceProvider);
    // 在真实设备工作区验证 macOS 切换入口和页面状态。
    final surfaceFinder = find.byKey(const Key('dashboardWorkspaceSurface'));
    final hide = find.byTooltip('隐藏侧边栏');
    expect(tester.getTopLeft(hide), const Offset(80, 4));
    expect(tester.getSize(hide), const Size.square(28));
    final original = tester.getTopLeft(surfaceFinder);
    await tester.tap(hide);
    await tester.pumpAndSettle();
    final show = find.byTooltip('显示侧边栏');
    expect(tester.getTopLeft(show), const Offset(80, 4));
    expect(tester.getTopLeft(surfaceFinder), const Offset(0, 36));
    expect(find.byType(PrimaryRail), findsNothing);
    tester.view.physicalSize = const Size(980, 900);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(surfaceFinder), const Offset(0, 36));
    expect(show, findsNothing);
    expect(hide, findsNothing);
    tester.view.physicalSize = const Size(1200, 900);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(show), const Offset(80, 4));
    await tester.tap(show);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(surfaceFinder), original);
    expect(container.read(selectedDeviceProvider), selected);
    expect(container.read(selectedToolTabProvider), 2);
    // Windows 窗口按钮位于独立标题栏，侧栏开关与导航栏 12px 左边距对齐。
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    tester.binding.buildOwner!.reassemble(tester.binding.rootElement!);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(hide), const Offset(12, 4));
    await tester.tap(hide);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(show), const Offset(12, 4));
    expect(tester.getTopLeft(surfaceFinder), const Offset(0, 36));
    await tester.tap(show);
    tester.view.physicalSize = const Size(1200, 900);
    await tester.pumpAndSettle();
    expect(container.read(selectedDeviceProvider), selected);
    expect(container.read(selectedToolTabProvider), 2);
    debugDefaultTargetPlatformOverride = null;
    await tester.tap(find.byTooltip('控制台'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('consoleDockPanel')), findsOneWidget);
    expect(container.read(selectedDeviceProvider), selected);
    expect(container.read(selectedToolTabProvider), 2);

    router.goNamed(AppRouteNames.systemVersions);
    await tester.pumpAndSettle();
    expect(container.read(selectedDeviceProvider), isNull);
    expect(container.read(selectedToolTabProvider), -5);
    expect(find.byType(SystemVersionsPage), findsOneWidget);
    expect(find.byKey(const Key('consoleDockPanel')), findsOneWidget);
    expect(find.byTooltip('系统版本'), findsOneWidget);
    await tester.tap(find.byTooltip('模拟器管理'));
    await tester.pumpAndSettle();
    expect(container.read(selectedToolTabProvider), -2);
    expect(find.byType(EmulatorListPanel), findsOneWidget);
    expect(find.byTooltip('在独立窗口显示'), findsNothing);
    expect(find.byKey(const Key('consoleDockPanel')), findsOneWidget);
    router.goNamed(AppRouteNames.devices);
    await tester.pumpAndSettle();
    expect(find.text('Market Phone'), findsWidgets);
    // 工具目录与终端操作统一移入设置，设备工具栏只保留设备操作。
    expect(find.byTooltip('打开工具目录'), findsNothing);
    expect(find.byTooltip('重启调试服务'), findsNothing);
    expect(find.text('连接设备'), findsOneWidget);
    expect(find.byKey(const Key('deviceFilter-online')), findsOneWidget);
    expect(find.text('备注/用途'), findsNothing);
    expect(find.text('QA phone'), findsNothing);
    await tester.enterText(find.byKey(const Key('deviceListSearch')), 'qa phone');
    await tester.pumpAndSettle();
    expect(find.text('Market Phone'), findsWidgets);
    expect(find.byTooltip('设备操作 · Market Phone'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('deviceListSearch')), 'no-match');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的设备'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('deviceListSearch')), 'market');
    await tester.tap(find.byKey(const Key('deviceFilter-online')));
    await tester.pumpAndSettle();
    expect(find.text('Market Phone'), findsWidgets);
    // 真实设置目录接入验证：平台可用分类内容齐全，宽窄导航复用同一套控件。
    router.goNamed(AppRouteNames.settings);
    tester.view.physicalSize = const Size(1600, 950);
    await tester.pumpAndSettle();
    final settingsBeforeNavigation = container.read(appSettingsProvider);
    // 恢复原侧栏后，设置分类与一级入口仍须同时保持选中。
    final categoryNav = find.byKey(const ValueKey('settings-nav-general'));
    expect(tester.widget<AppNavigationItem>(categoryNav).selected, isTrue);
    final settingsNav = find.descendant(
      of: find.byTooltip('设置'),
      matching: find.byType(AppNavigationItem),
    );
    expect(tester.widget<AppNavigationItem>(settingsNav).selected, isTrue);
    final workspace = tester.widget<SettingsWorkspace>(
      find.byType(SettingsWorkspace),
    );
    expect(
      workspace.items.map((item) => item.category).toSet(),
      settingsCategories,
    );
    expect(
      workspace.items.map((item) => item.id).toSet().length,
      workspace.items.length,
    );
    expect(find.byKey(const ValueKey('settings-nav-permissions')), findsNothing);
    for (final category in workspace.items.map((item) => item.category).toSet()) {
      await tester.tap(find.byKey(ValueKey('settings-nav-${category.name}')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(ValueKey('settings-content-${category.name}')),
        findsOneWidget,
      );
      if (category == SettingsCategory.shortcuts) {
        _expectShortcutSections(tester, 'zh');
      }
    }
    final settingsSearch = find.byKey(const ValueKey('settings-search'));
    await tester.enterText(settingsSearch, '声音');
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('settings-result-audioForwarding')),
    );
    await tester.pumpAndSettle();
    expect(find.text('音频转发').hitTestable(), findsOneWidget);
    tester.view.physicalSize = const Size(900, 900);
    await tester.pumpAndSettle();
    for (final category in workspace.items.map((item) => item.category).toSet()) {
      final tab = find.byKey(ValueKey('settings-tab-${category.name}'));
      await tester.ensureVisible(tab);
      await tester.pumpAndSettle();
      await tester.tap(tab);
      await tester.pumpAndSettle();
      expect(
        find.byKey(ValueKey('settings-content-${category.name}')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    }
    expect(container.read(appSettingsProvider), same(settingsBeforeNavigation));
    // 通过真实搜索入口操作设置，验证重构后的 UI 仍落盘而非仅更新展示。
    Future<Finder> openSetting(String id) async {
      final items = tester
          .widget<SettingsWorkspace>(find.byType(SettingsWorkspace))
          .items;
      final item = items.singleWhere((item) => item.id == id);
      await tester.enterText(settingsSearch, item.title);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('settings-result-$id')));
      await tester.pumpAndSettle();
      return find
          .ancestor(
            of: find.text(item.title),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Padding &&
                  widget.padding ==
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            ),
          )
          .first;
    }

    // 码率、分辨率菜单与触发按钮在宽窄内容区保持左右边缘一致。
    for (final width in [900.0, 1600.0]) {
      tester.view.physicalSize = Size(width, 900);
      await tester.pumpAndSettle();
      for (final id in ['videoBitrate', 'maxResolution']) {
        final row = await openSetting(id);
        final selector = find.descendant(
          of: row,
          matching: find.byType(PopupMenuButton<int>),
        );
        final buttonRect = tester.getRect(selector);
        final arrow = find.descendant(
          of: selector,
          matching: find.byIcon(CupertinoIcons.chevron_down),
        );
        expect(buttonRect.right - tester.getRect(arrow).right, closeTo(13, 0.01));
        await tester.tap(selector);
        await tester.pumpAndSettle();
        final entries = find.byType(PopupMenuItem<int>);
        expectPopupMenuInkBounds(tester, entries);
        // 最长选项也应在菜单内单行显示。
        for (final label in tester.renderObjectList<RenderParagraph>(
          find.descendant(of: entries, matching: find.byType(RichText)),
        )) {
          expect(label.getMaxIntrinsicWidth(double.infinity),
              lessThanOrEqualTo(label.size.width + 0.01));
        }
        final menuRect = tester.getRect(entries.first);
        expect(menuRect.left, closeTo(buttonRect.left, 0.01));
        expect(menuRect.right, closeTo(buttonRect.right, 0.01));
        expect(menuRect.top, greaterThanOrEqualTo(buttonRect.bottom));
        await tester.tap(find.byType(PopupMenuItem<int>).last);
        await tester.pumpAndSettle();
      }
    }
    expect(
      (await SharedPreferences.getInstance()).getInt(
        'settings.mirrorVideoBitrate',
      ),
      32000000,
    );
    expect(
      (await SharedPreferences.getInstance()).getInt('settings.mirrorMaxSize'),
      1920,
    );
    var row = await openSetting('mirrorAlwaysOnTop');
    await tester.tap(
      find.descendant(of: row, matching: find.byType(CupertinoSwitch)),
    );
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(
      container.read(appSettingsProvider).scrcpyAlwaysOnTop,
      !settingsBeforeNavigation.scrcpyAlwaysOnTop,
    );
    expect(
      prefs.getBool('settings.scrcpyAlwaysOnTop'),
      !settingsBeforeNavigation.scrcpyAlwaysOnTop,
    );
    row = await openSetting('forceHostRecording');
    await tester.tap(
      find.descendant(of: row, matching: find.byType(CupertinoSwitch)),
    );
    await tester.pumpAndSettle();
    expect(
      prefs.getBool('settings.forceHostRecording'),
      !settingsBeforeNavigation.forceHostRecording,
    );
    row = await openSetting('autoIdentifyInterval');
    expect(
      tester
          .widget<PopupMenuButton<int>>(
            find.descendant(
              of: row,
              matching: find.byType(PopupMenuButton<int>),
            ),
          )
          .enabled,
      isFalse,
    );
    row = await openSetting('autoIdentifyForegroundApp');
    await tester.tap(
      find.descendant(of: row, matching: find.byType(CupertinoSwitch)),
    );
    await tester.pumpAndSettle();
    expect(prefs.getBool('settings.autoIdentifyForegroundApp'), isTrue);
    row = await openSetting('autoIdentifyInterval');
    final interval = find.descendant(
      of: row,
      matching: find.byType(PopupMenuButton<int>),
    );
    expect(tester.widget<PopupMenuButton<int>>(interval).enabled, isTrue);
    // 切换到最长秒数时保持紧凑宽度，箭头与其他投屏设置对齐。
    final intervalRect = tester.getRect(interval);
    expect(intervalRect.width, 100);
    final intervalArrow = find.descendant(
      of: interval,
      matching: find.byIcon(CupertinoIcons.chevron_down),
    );
    expect(intervalRect.right - tester.getRect(intervalArrow).right, 13);
    await tester.tap(interval);
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(PopupMenuItem<int>).last).width, 100);
    await tester.tap(find.text('10 秒'));
    await tester.pumpAndSettle();
    expect(prefs.getInt('settings.autoIdentifyInterval'), 10);
    expect(tester.getRect(interval).width, intervalRect.width);
    expect(
      container.read(appSettingsProvider).mirrorAudioEnabled,
      settingsBeforeNavigation.mirrorAudioEnabled,
    );
    // macOS 同样保留八类设置，独立权限管理不再进入目录或搜索结果。
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    router.goNamed(AppRouteNames.devices);
    await tester.pumpAndSettle();
    router.goNamed(AppRouteNames.settings);
    tester.view.physicalSize = const Size(1600, 950);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-nav-permissions')), findsNothing);
    expect(
      tester.widget<SettingsWorkspace>(find.byType(SettingsWorkspace))
          .items.map((item) => item.category).toSet(),
      settingsCategories,
    );
    await tester.enterText(settingsSearch, 'macOS 权限');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-result-macosPermissions')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    disposed = true;
    debugDefaultTargetPlatformOverride = null;
    await tester.pumpAndSettle();
  });

  for (final language in ['zh', 'en']) {
    for (final brightness in Brightness.values) {
      testWidgets('帮助中心在 $language $brightness 无需选择设备且切页保留浏览状态', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(1200, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        // 导航测试不发起首页更新查询，避免留下网络超时定时器。
        SharedPreferences.setMockInitialValues({
          'settings.automaticUpdates': false,
        });
        final container = ProviderContainer(
          overrides: [
            adbServiceProvider.overrideWithValue(FakeAdbService()),
            iosDeviceServiceProvider.overrideWithValue(_Ios()),
            discoveredDevicesProvider.overrideWith(
              (ref) => Stream.value(<DiscoveredDevice>[]),
            ),
            deviceRegistryProvider.overrideWith(_Registry.new),
            runningEmulatorCountsProvider.overrideWithValue(noRunningEmulators),
            cachedDeviceOverviewProvider(_device.id).overrideWith(
              (ref) async => DeviceOverview.fromJson({'name': 'Market Phone'}),
            ),
            hostNetworkProvider.overrideWith(_HostNetwork.new),
            adbEnvironmentProvider.overrideWith(_ReadyAdb.new),
            emulatorListProvider.overrideWith((ref) async => []),
            emulatorConnectionsProvider.overrideWith((ref) async => {}),
          ],
        );
        var disposed = false;
        addTearDown(() {
          if (!disposed) container.dispose();
        });
        final router = container.read(appRouterProvider);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              routerConfig: router,
              locale: Locale(language),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizationsDelegate(),
                ...GlobalMaterialLocalizations.delegates,
              ],
              theme: buildAppTheme(brightness),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // 在实际分类控件中验证中英文、明暗主题的最小宽度布局。
        tester.view.physicalSize = const Size(900, 700);
        router.goNamed(AppRouteNames.settings);
        await tester.pumpAndSettle();
        await expectSettingsSelectorInk(tester);
        tester.view.physicalSize = const Size(1600, 900);
        await tester.pumpAndSettle();
        await expectSettingsSelectorInk(tester);
        tester.view.physicalSize = const Size(900, 700);
        await tester.pumpAndSettle();
        final categories = tester
            .widget<SettingsWorkspace>(find.byType(SettingsWorkspace))
            .items
            .map((item) => item.category)
            .toSet();
        for (final category in categories) {
          final tab = find.byKey(ValueKey('settings-tab-${category.name}'));
          await tester.ensureVisible(tab);
          await tester.pumpAndSettle();
          await tester.tap(tab);
          await tester.pumpAndSettle();
          if (category == SettingsCategory.shortcuts) {
            _expectShortcutSections(tester, language);
          }
          expect(tester.takeException(), isNull, reason: category.name);
        }
        router.goNamed(AppRouteNames.devices);
        tester.view.physicalSize = const Size(1200, 900);
        await tester.pumpAndSettle();
        final label = language == 'zh' ? '帮助中心' : 'Help Center';
        final entry = find.byTooltip(label);
        final webView = find.byType(InAppWebViewWidget);
        expect(container.read(selectedDeviceProvider), isNull);
        expect(find.byType(InAppWebViewWidget, skipOffstage: false), findsNothing);
        expect(
          find.descendant(
            of: entry,
            matching: find.byIcon(CupertinoIcons.question_circle),
          ),
          findsOneWidget,
        );

        await tester.tap(entry);
        await tester.pumpAndSettle();
        expect(router.routeInformationProvider.value.uri.path, '/wan-android');
        expect(container.read(selectedToolTabProvider), 13);
        expect(container.read(selectedDeviceProvider), isNull);
        expect(webView, findsOneWidget);
        expect(tester.widget<InAppWebViewWidget>(webView).title, label);
        expect(
          find.descendant(of: webView, matching: find.text(label)),
          findsOneWidget,
        );
        expect(
          tester
              .widget<InAppWebView>(find.byType(InAppWebView))
              .platform
              .params
              .initialUrlRequest
              ?.url
              .toString(),
          'https://solomanlove.github.io/AnyDeckWeb/help.html',
        );

        final pageState = tester.state(webView);
        final browserState = tester.state(find.byType(InAppWebView));
        router.goNamed(AppRouteNames.systemVersions);
        await tester.pumpAndSettle();
        expect(webView, findsNothing);
        await tester.tap(entry);
        await tester.pumpAndSettle();
        expect(tester.state(webView), same(pageState));
        expect(tester.state(find.byType(InAppWebView)), same(browserState));
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        disposed = true;
        await tester.pumpAndSettle();
      });
    }
  }
}
