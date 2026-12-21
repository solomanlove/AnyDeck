part of 'dashboard_device_responsive_test.dart';

/// 在 macOS 主窗口内对照折叠、展开和中途反向切换的导航位置与交互。
void _testDashboardTopNavigation(TestDefaultBinaryMessenger messenger) {
  // 测试环境没有原生通知处理器，立即完成启动清理，避免留下超时计时器。
  final macOS = TargetPlatformVariant.only(TargetPlatform.macOS);
  const notifications = MethodChannel('any_deck/notifications');
  setUp(() {
    messenger.setMockMethodCallHandler(
      notifications,
      (call) async => call.method == 'ready' ? [] : null,
    );
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(notifications, null);
  });

  final top = find.byKey(const Key('dashboardTopNavigation'));
  Finder entry(String label) =>
      find.descendant(of: top, matching: find.byTooltip(label));

  // 直接操作真实路由与设备工具，覆盖顶部禁止排序、侧栏拖动、右键和离线时的禁用边界。
  testWidgets('设备工作台仅侧栏可拖动排序，顶部保留切页、隐藏、控制台和返回', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = await _pumpDashboard(
      tester,
      counts: (android: 2, harmony: 0, ios: 0),
    );
    final tabs = deviceTabsProvider(PlatformDistributionType.android);
    final router = container.read(appRouterProvider);
    String path() => router.routeInformationProvider.value.uri.path;
    Finder tool(int id) => find.byKey(ValueKey('rail-tab-$id'));

    await tester.tap(find.byTooltip('隐藏侧边栏'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('2台安卓模拟器运行中'), findsOneWidget);
    expect(
      entry('文件互传'),
      AnyDeckBuildFeatures.shareCore ? findsOneWidget : findsNothing,
    );
    for (final label in [
      '设备管理',
      '模拟器管理',
      '投屏接收',
      '系统版本',
      '帮助中心',
      'AI MCP',
      '控制台',
      '设置',
    ]) {
      expect(entry(label).hitTestable(), findsOneWidget, reason: label);
    }
    router.go('/devices/responsive-beta/overview');
    await tester.pumpAndSettle();
    final selected = container.read(selectedDeviceProvider);
    expect(selected?.isOnline, isFalse);
    expect(
      tester.widget<Material>(top).color,
      buildAppTheme(Brightness.light).navigationSurface,
    );
    final order = container.read(tabs).visible;
    for (final id in order) {
      expect(tool(id).hitTestable(), findsOneWidget);
      expect(tester.getCenter(tool(id)).dy, 18);
    }
    // 标签管理入口属于侧栏身份区，顶部模式只保留返回设备管理入口。
    expect(entry('管理手机标签页'), findsNothing);
    await tester.tap(find.byTooltip('显示侧边栏'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('管理手机标签页'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('device-tabs-android')), findsOneWidget);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('隐藏侧边栏'));
    await tester.pumpAndSettle();
    expect(entry('返回设备管理').hitTestable(), findsOneWidget);

    await tester.tap(tool(3));
    await tester.pumpAndSettle();
    expect(path(), '/devices/responsive-beta/overview');
    const windowChannel = MethodChannel('window_manager');
    var windowDrags = 0;
    messenger.setMockMethodCallHandler(windowChannel, (call) async {
      if (call.method == 'startDragging') windowDrags++;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(windowChannel, null));
    final mouse = await tester.startGesture(
      tester.getCenter(tool(2)),
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveBy(const Offset(-20, 0));
    await tester.pump();
    await mouse.moveTo(tester.getCenter(tool(0)));
    await tester.pump(const Duration(milliseconds: 300));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(windowDrags, 1);
    expect(container.read(tabs).visible, order);
    expect(path(), '/devices/responsive-beta/overview');

    await tester.tap(tool(2), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(path(), '/devices/responsive-beta/apps');
    final appsState = tester.state(find.byType(AppsTab));
    await tester.tap(entry('控制台'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('consoleDockPanel')), findsOneWidget);
    expect(container.read(selectedDeviceProvider), selected);
    expect(container.read(selectedToolTabProvider), 2);
    await tester.tap(find.byTooltip('显示侧边栏'));
    await tester.pumpAndSettle();
    expect(top, findsNothing);
    final sidebarMouse = await tester.startGesture(
      tester.getCenter(tool(2)),
      kind: PointerDeviceKind.mouse,
    );
    await sidebarMouse.moveBy(const Offset(0, -20));
    await tester.pump();
    await sidebarMouse.moveTo(tester.getCenter(tool(0)));
    await tester.pump(const Duration(milliseconds: 300));
    await sidebarMouse.up();
    await tester.pumpAndSettle();
    expect(container.read(tabs).visible.take(3), [2, 0, 1]);
    expect(
      tester.getCenter(tool(2)).dy,
      lessThan(tester.getCenter(tool(0)).dy),
    );
    expect(tester.state(find.byType(AppsTab)), same(appsState));
    await tester.tap(find.byTooltip('隐藏侧边栏'));
    await tester.pumpAndSettle();
    expect(tester.state(find.byType(AppsTab)), same(appsState));
    await tester.tap(
      tool(2),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('隐藏此标签页'));
    await tester.pumpAndSettle();
    expect(tool(2), findsNothing);
    expect(path(), '/devices/responsive-beta/overview');
    await tester.tap(entry('返回设备管理'));
    await tester.pumpAndSettle();
    expect(path(), '/devices');
    expect(container.read(selectedDeviceProvider), isNull);
    expect(entry('模拟器管理').hitTestable(), findsOneWidget);
    expect(find.byKey(const Key('consoleDockPanel')), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: macOS);

  testWidgets('跨过 1000 px 断点自动切换顶部导航并保留宽窗偏好', (tester) async {
    tester.view.physicalSize = const Size(1000, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pumpDashboard(tester);
    final rail = find.byType(PrimaryRail);
    final workspace = find.byKey(const Key('dashboardWorkspaceSurface'));
    expect(tester.getSize(rail).width, 180);
    for (var i = 0; i < 2; i++) {
      tester.view.physicalSize = const Size(999, 1000);
      await tester.pumpAndSettle();
      expect(rail, findsNothing);
      expect(tester.getTopLeft(workspace), const Offset(0, 36));
      expect(entry('设备管理').hitTestable(), findsOneWidget);
      expect(entry('设置').hitTestable(), findsOneWidget);
      expect(find.byTooltip('显示侧边栏'), findsNothing);
      expect(tester.getTopLeft(entry('设备管理')).dx, 89);
      tester.view.physicalSize = const Size(1000, 1000);
      await tester.pumpAndSettle();
      expect(top, findsNothing);
      expect(find.byTooltip('隐藏侧边栏'), findsOneWidget);
      expect(tester.getSize(rail).width, 180);
      expect(tester.takeException(), isNull);
    }
  }, variant: macOS);

  testWidgets('窄窗顶部更多功能可切换全局页面和设备工具，放大后保持选中', (tester) async {
    // 隐藏开关后 320 px 可容纳八个图标，进一步缩窄以覆盖溢出菜单。
    tester.view.physicalSize = const Size(300, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = await _pumpDashboard(tester);
    final router = container.read(appRouterProvider);
    Finder menuItem(int id) => find.byWidgetPredicate(
      (widget) => widget is PopupMenuItem<int> && widget.value == id,
    );
    expect(top, findsOneWidget);
    expect(find.descendant(of: top, matching: find.byType(Text)), findsNothing);
    await tester.tap(entry('更多功能'));
    await tester.pumpAndSettle();
    await tester.tap(menuItem(-5));
    await tester.pumpAndSettle();
    expect(container.read(selectedToolTabProvider), -5);
    expect(entry('设置').hitTestable(), findsOneWidget);
    router.go('/devices/responsive-beta/overview');
    await tester.pumpAndSettle();
    expect(entry('返回设备管理').hitTestable(), findsOneWidget);
    await tester.tap(entry('更多功能'));
    await tester.pumpAndSettle();
    expect(tester.widget<PopupMenuItem<int>>(menuItem(3)).enabled, isFalse);
    await tester.tap(menuItem(2));
    await tester.pumpAndSettle();
    expect(container.read(selectedToolTabProvider), 2);
    tester.view.physicalSize = const Size(1200, 1100);
    await tester.pumpAndSettle();
    final apps = find.byKey(const ValueKey('rail-tab-2'));
    expect(apps.hitTestable(), findsOneWidget);
    expect(
      tester
          .widget<Icon>(find.descendant(of: apps, matching: find.byType(Icon)))
          .color,
      Theme.of(tester.element(apps)).colorScheme.primary,
    );
    expect(entry('更多功能'), findsNothing);
    expect(tester.takeException(), isNull);
  }, variant: macOS);

  // 只更换测试设备的平台，与 Android 不同的顺序、隐藏项和离线限制应即时生效。
  for (final platform in [
    PlatformDistributionType.harmony,
    PlatformDistributionType.ios,
  ]) {
    testWidgets('${platform.displayName} 工作台读取本平台的标签布局', (tester) async {
      tester.view.physicalSize = const Size(960, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = await _pumpDashboard(
        tester,
        language: 'en',
        textScale: 1.6,
      );
      final registry = container.read(deviceRegistryProvider.notifier);
      registry.state = [
        registry.state.last.copyWith(
          isHarmony: platform == PlatformDistributionType.harmony,
          isIos: platform == PlatformDistributionType.ios,
        ),
      ];
      final provider = deviceTabsProvider(platform);
      await container.read(provider.notifier).setVisible(1, false);
      await container.read(provider.notifier).reorder(2, 0);
      container.read(appRouterProvider).go('/devices/responsive-beta/overview');
      await tester.pumpAndSettle();
      expect(top, findsOneWidget);
      Finder tool(int id) => find.byKey(ValueKey('rail-tab-$id'));
      expect(tool(1), findsNothing);
      expect(tool(15), findsNothing);
      expect(
        tool(5),
        platform == PlatformDistributionType.ios
            ? findsNothing
            : findsOneWidget,
      );
      expect(
        tester.getCenter(tool(2)).dx,
        lessThan(tester.getCenter(tool(0)).dx),
      );
      await tester.tap(tool(2));
      await tester.pumpAndSettle();
      expect(container.read(selectedToolTabProvider), 0);
      expect(tester.takeException(), isNull);
    }, variant: macOS);
  }

  for (final language in ['zh', 'en']) {
    testWidgets('$language 窄窗隐藏侧栏开关且导航不遮挡设备标题', (tester) async {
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
        expect(show, findsNothing);
        expect(hide, findsNothing);
        final title = tester.getRect(find.byType(DashboardHeaderTitle));
        expect(tester.getRect(top).overlaps(title), isFalse);
        expect(title.width, greaterThan(0));
        expect(tester.takeException(), isNull);
      }
    }, variant: macOS);

    for (final brightness in Brightness.values) {
      testWidgets('$language ${brightness.name} 设备与设置标题栏切换时对齐一致', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(1200, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final container = await _pumpDashboard(
          tester,
          language: language,
          brightness: brightness,
        );
        // 在动画中途反向切换，按钮位置和工作区内容应保持稳定。
        final hide = find.byTooltip(
          language == 'zh' ? '隐藏侧边栏' : 'Hide Sidebar',
        );
        final show = find.byTooltip(
          language == 'zh' ? '显示侧边栏' : 'Show Sidebar',
        );
        final header = find.byType(DashboardHeaderBar);
        final initialHeader = tester.getRect(header);
        final headerTitle = find.byType(DashboardHeaderTitle);
        final initialTitle = tester.getRect(headerTitle);
        await tester.tap(hide);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.getTopLeft(show), const Offset(80, 4));
        expect(tester.getRect(header).left, lessThan(initialHeader.left));
        expect(tester.getRect(headerTitle).top, greaterThan(initialTitle.top));
        expect(tester.getRect(top).bottom, tester.getRect(header).top);
        expect(
          tester.getRect(headerTitle).overlaps(tester.getRect(show)),
          isFalse,
        );
        await tester.tap(show);
        await tester.pumpAndSettle();
        expect(tester.getRect(header), initialHeader);
        // 折叠后设备页与其他页面共用顶部导航，切换路由不改变标题位置和底色。
        await tester.tap(hide);
        await tester.pumpAndSettle();
        final hiddenHeader = tester.getRect(header);
        final hiddenTitle = tester.getRect(headerTitle);
        expect(hiddenHeader.topLeft, const Offset(0, 36));
        expect(hiddenHeader.height, initialHeader.height);
        expect(hiddenTitle.left, 28);
        expect(hiddenTitle.top, initialTitle.top + 36);
        final l10n = AppLocalizations(Locale(language));
        final theme = buildAppTheme(brightness);
        final devices = entry(l10n.t('devices'));
        final firstTab = tester.getRect(devices);
        expect(
          find.descendant(of: devices, matching: find.text(l10n.t('devices'))),
          findsOneWidget,
        );
        for (final (key, index) in [
          ('settings', 12),
          ('emulators', -2),
          ('devices', -1),
        ]) {
          final tab = entry(l10n.t(key));
          await tester.tap(tab, kind: PointerDeviceKind.mouse);
          await tester.pumpAndSettle();
          expect(container.read(selectedToolTabProvider), index);
          final icon = find.descendant(of: tab, matching: find.byType(Icon));
          expect(tester.widget<Icon>(icon).color, theme.colorScheme.primary);
          expect(tester.getRect(top), const Rect.fromLTWH(0, 0, 1200, 36));
          expect(tester.getRect(devices), firstTab);
          expect(tester.widget<Material>(top).color, theme.navigationSurface);
          expect(Theme.of(tester.element(show)).colorScheme, theme.colorScheme);
          expect(tester.getRect(header), hiddenHeader);
          expect(tester.getRect(headerTitle).topLeft, hiddenTitle.topLeft);
          expect(
            tester.getRect(tab).left,
            greaterThan(tester.getRect(show).right),
          );
          expect(
            tester.getRect(tab).bottom,
            lessThanOrEqualTo(hiddenHeader.top),
          );
          expect(find.byType(PrimaryRail), findsNothing);
        }
        await tester.tap(show);
        await tester.pumpAndSettle();
        expect(tester.getRect(headerTitle), initialTitle);
        expect(tester.takeException(), isNull);
        // 侧栏保持原应用主题，设备页局部中性主题只作用于右侧。
        expect(
          Theme.of(tester.element(find.byType(PrimaryRail))).colorScheme,
          buildAppTheme(brightness).colorScheme,
        );
        await expectDashboardSurfaceSeparation(tester, showFooter: true);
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
          const RoundedRectangleBorder(borderRadius: AppThemeSizes.radiusLarge),
        );
        final icon = find.descendant(
          of: refreshButton,
          matching: find.byType(Icon),
        );
        expect(
          tester.getRect(icon).right,
          lessThan(tester.getRect(label).left),
        );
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
        await expectDashboardSurfaceSeparation(tester, showFooter: false);
        expect(tester.getRect(bar), deviceBar);
        expect(tester.getTopLeft(title.first), deviceTitle.topLeft);
        expect(tester.getTopLeft(title.last), deviceSubtitle.topLeft);
        await tester.tap(find.byKey(const Key('settings-nav-mirroring')));
        await tester.pumpAndSettle();
        // 隐藏底栏后，设置正文应延伸到工作区底部。
        expect(
          tester.getBottomRight(
            find.byKey(const Key('settings-content-mirroring')),
          ),
          tester.getBottomRight(find.byKey(const Key('dashboardWorkspaceSurface'))),
        );
        container.read(appRouterProvider).go('/emulators');
        await tester.pumpAndSettle();
        await expectDashboardSurfaceSeparation(tester, showFooter: false);
        expect(tester.takeException(), isNull);
      }, variant: macOS);
    }
  }
}
