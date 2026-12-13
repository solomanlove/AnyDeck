import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/router/dashboard_route.dart';
import 'package:any_deck/app/theme/app_theme.dart';
import 'package:any_deck/app/theme/app_icon.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/device_info/device_overview.dart';
import 'package:any_deck/core/mcp/models/mcp_server_config.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/features/console/controller/console_dock_controller.dart';
import 'package:any_deck/features/dashboard_screen.dart';
import 'package:any_deck/features/mcp/controller/mcp_server_controller.dart';
import 'package:any_deck/features/overview/widget/system_versions_page.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// 导航测试不启动设备探测、MCP Server 或原生窗口。
class _EmptyRegistry extends DeviceRegistryNotifier {
  @override
  List<RegisteredDevice> build() => [];
}

class _IdleMcp extends McpServerNotifier {
  @override
  McpServerState build() => const McpServerState(
    isRunning: false,
    statusText: '',
    config: McpServerConfig(),
    registeredTools: [],
  );
}

void main() {
  for (final language in ['zh', 'en']) {
    for (final brightness in Brightness.values) {
      for (final width in [900.0, 1400.0]) {
        testWidgets('$language $brightness $width App 文案与 Logo 居中，窄栏仅显示 Logo', (
          tester,
        ) async {
          tester.view.physicalSize = Size(width, 950);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final container = ProviderContainer(
            overrides: [
              deviceRegistryProvider.overrideWith(_EmptyRegistry.new),
              runningEmulatorCountsProvider.overrideWithValue(noRunningEmulators),
              mcpServerProvider.overrideWith(_IdleMcp.new),
            ],
          );
          addTearDown(container.dispose);
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                locale: Locale(language),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: const [
                  AppLocalizationsDelegate(),
                  ...GlobalMaterialLocalizations.delegates,
                ],
                theme: buildAppTheme(brightness),
                home: const Scaffold(
                  body: Row(children: [PrimaryRail(selectedDevice: null)]),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final logo = find.byWidgetPredicate(
            (widget) =>
                widget is Image &&
                widget.image == const AssetImage(AppIcons.appLogo),
          );
          final tagline = find.text(
            language == 'zh' ? '万能控制台' : 'Universal Console',
          );
          expect(logo, findsOneWidget);
          if (width >= 1000) {
            expect(tagline, findsOneWidget);
            final labels = find.byKey(const ValueKey('app-identity-labels'));
            expect(
              tester.getCenter(labels).dy,
              closeTo(tester.getCenter(logo).dy, 0.01),
            );
            expect(
              tester.getTopLeft(tagline).dx,
              tester.getTopLeft(find.text('AnyDeck')).dx,
            );
            expect(
              tester.getTopLeft(tagline).dy,
              greaterThan(tester.getBottomLeft(find.text('AnyDeck')).dy),
            );
          } else {
            expect(tagline, findsNothing);
            expect(find.text('AnyDeck'), findsNothing);
          }
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }
    }
  }

  testWidgets('设备侧栏正文和 Tooltip 使用概览缓存中的商品名', (tester) async {
    const device = DiscoveredDevice(
      id: '192.0.2.5:5555',
      status: 'offline',
      model: 'PKH110',
    );
    final overview = DeviceOverview.fromJson({
      'name': 'OPPO Find N5',
      'model': 'PKH110',
      'brand': 'OPPO',
    });
    tester.view.physicalSize = const Size(1400, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        deviceRegistryProvider.overrideWith(_EmptyRegistry.new),
        runningEmulatorCountsProvider.overrideWithValue(noRunningEmulators),
        mcpServerProvider.overrideWith(_IdleMcp.new),
        cachedDeviceOverviewProvider(device.id).overrideWith(
          (ref) async => overview,
        ),
        deviceOverviewProvider(device.id).overrideWith(
          (ref) => Stream.value(overview),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(selectedToolTabProvider.notifier).select(0);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [AppLocalizationsDelegate()],
          theme: buildAppTheme(Brightness.light),
          home: const Scaffold(body: PrimaryRail(selectedDevice: device)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('OPPO Find N5'), findsOneWidget);
    expect(find.text('PKH110'), findsNothing);
    expect(find.byTooltip('OPPO Find N5 · Wi-Fi (Devices)'), findsOneWidget);
  });

  testWidgets('系统版本位于文件互传下面，控制台紧邻设置上方且不改变路由', (tester) async {
    tester.view.physicalSize = const Size(1400, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        deviceRegistryProvider.overrideWith(_EmptyRegistry.new),
        runningEmulatorCountsProvider.overrideWithValue(noRunningEmulators),
        mcpServerProvider.overrideWith(_IdleMcp.new),
      ],
    );
    addTearDown(container.dispose);
    final router = GoRouter(
      initialLocation: '/devices',
      routes: [
        ShellRoute(
          builder: (context, state, child) => Scaffold(
            body: Row(
              children: [
                const PrimaryRail(selectedDevice: null),
                Expanded(child: child),
              ],
            ),
          ),
          routes: [
            GoRoute(
              path: '/devices',
              name: AppRouteNames.devices,
              builder: (context, state) => const Text('device workspace'),
            ),
            GoRoute(
              path: '/system-versions',
              name: AppRouteNames.systemVersions,
              builder: (context, state) => const SystemVersionsPage(),
            ),
            GoRoute(
              path: '/settings',
              name: AppRouteNames.settings,
              builder: (context, state) => const Text('settings workspace'),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizationsDelegate(),
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: buildAppTheme(Brightness.light),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final versions = find.byTooltip('系统版本');
    final share = find.byTooltip('文件互传');
    final console = find.byTooltip('控制台');
    final settings = find.byTooltip('设置');
    expect(
      tester.getTopLeft(versions).dy,
      greaterThan(tester.getTopLeft(share).dy),
    );
    expect(
      tester.getTopLeft(settings).dy - tester.getTopLeft(console).dy,
      lessThan(70),
    );
    final tabBefore = container.read(selectedToolTabProvider);
    await tester.tap(console);
    await tester.pumpAndSettle();
    expect(container.read(consoleDockProvider).isOpen, isTrue);
    expect(container.read(selectedToolTabProvider), tabBefore);
    expect(router.routeInformationProvider.value.uri.path, '/devices');
    expect(find.text('device workspace'), findsOneWidget);
    await tester.tap(versions);
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/system-versions');
    expect(find.byType(SystemVersionsPage), findsOneWidget);
    expect(container.read(consoleDockProvider).isOpen, isTrue);
    expect(find.text('关闭'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    for (final language in ['zh', 'en']) {
      testWidgets('系统版本三平台切换在窄窗口 $language $brightness 可用', (tester) async {
        tester.view.physicalSize = const Size(624, 400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              locale: Locale(language),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizationsDelegate(),
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              theme: buildAppTheme(brightness),
              home: const Scaffold(body: SystemVersionsPage()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('API 37'), findsWidgets);
        expect(find.textContaining('2026-10-13'), findsOneWidget);
        await tester.tap(find.text('HarmonyOS'));
        // 标题栏需先完成双击判定，再执行平台切换的单击回调。
        await tester.pump(kDoubleTapTimeout);
        await tester.pumpAndSettle();
        expect(find.text('HarmonyOS 7.0.0（当前最新）'), findsOneWidget);
        expect(find.textContaining('2026-10-07'), findsOneWidget);
        await tester.tap(find.text('iOS'));
        await tester.pump(kDoubleTapTimeout);
        await tester.pumpAndSettle();
        expect(find.text('iOS 27'), findsWidgets);
        expect(find.textContaining('2026-06-07'), findsWidgets);
        final copyImpact = find.byTooltip('复制编译与适配要求');
        await tester.ensureVisible(copyImpact);
        await tester.pumpAndSettle();
        expect(copyImpact.hitTestable(), findsOneWidget);
        tester.view.physicalSize = const Size(624, 180);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
}
