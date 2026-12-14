part of 'widget_test.dart';

/// 在主窗口中验证手机标签页的排序、显隐、跳转和离线回退。
void _deviceTabNavigationCases() {
  // 使用真实 Dashboard 路由与鼠标手势，确保排序不会触发点击或切换页面。
  for (final width in [1200.0, 940.0]) {
    testWidgets('手机侧栏拖动、右键隐藏和弹窗恢复联动 $width', (tester) async {
      await _pumpDashboard(tester, size: Size(width, 1100), selectedTool: 0);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PrimaryRail)),
      );
      final provider = deviceTabsProvider(PlatformDistributionType.android);
      final router = container.read(appRouterProvider);
      Finder rail(int id) => find.byKey(ValueKey('rail-tab-$id'));
      final start = tester.getCenter(rail(2));
      final target = tester.getCenter(rail(0));
      final mouse = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveBy(const Offset(0, -20));
      await tester.pump();
      await mouse.moveTo(target);
      await tester.pump(const Duration(milliseconds: 300));
      await mouse.up();
      await tester.pumpAndSettle();
      expect(container.read(provider).visible.take(3), [2, 0, 1]);
      expect(tester.getCenter(rail(2)).dy, target.dy);
      expect(container.read(selectedToolTabProvider), 0);
      await tester.tap(rail(2));
      await tester.pumpAndSettle();
      expect(container.read(selectedToolTabProvider), 2);
      expect(router.routeInformationProvider.value.uri.path, endsWith('/apps'));

      await tester.tap(
        rail(2),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('隐藏此标签页'));
      await tester.pumpAndSettle();
      expect(rail(2), findsNothing);
      expect(container.read(selectedToolTabProvider), 0);
      expect(
        router.routeInformationProvider.value.uri.path,
        endsWith('/overview'),
      );

      await tester.tap(find.byTooltip('管理手机标签页'));
      await tester.pumpAndSettle();
      Finder toggle(int id) => find.descendant(
        of: find.byKey(ValueKey('device-tab-row-$id')),
        matching: find.byType(CupertinoSwitch),
      );
      await tester.tap(toggle(2));
      await tester.pumpAndSettle();
      expect(container.read(selectedToolTabProvider), 0);
      await tester.tap(toggle(0));
      await tester.pumpAndSettle();
      expect(container.read(selectedToolTabProvider), 2);
      expect(find.text('已显示 11 / 12'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      expect(rail(0), findsNothing);
      expect(rail(2).hitTestable(), findsOneWidget);
      expect(materialTooltip('返回设备管理').hitTestable(), findsOneWidget);
      // 最小窗口保留唯一入口，右键不能隐藏最后一项。
      for (final id in container.read(provider).visible.skip(1)) {
        await container.read(provider.notifier).setVisible(id, false);
      }
      tester.view.physicalSize = const Size(700, 400);
      await tester.pumpAndSettle();
      expect(rail(2).hitTestable(), findsOneWidget);
      expect(_railIcon(CupertinoIcons.ellipsis), findsNothing);
      await tester.tap(
        rail(2),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      expect(find.text('至少保留一个标签页'), findsOneWidget);
      expect(find.text('隐藏此标签页'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('隐藏项不会进入更多功能，设置恢复后重新出现', (tester) async {
    await _pumpDashboard(tester, size: const Size(1200, 500), selectedTool: 0);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PrimaryRail)),
    );
    final provider = deviceTabsProvider(PlatformDistributionType.android);
    await container.read(provider.notifier).setVisible(2, false);
    await tester.pumpAndSettle();
    await tester.tap(_railIcon(CupertinoIcons.ellipsis));
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuItem<int>), findsWidgets);
    expect(find.byIcon(AppNavigationIcons.apps), findsNothing);
    await tester.tapAt(const Offset(700, 250));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-nav-deviceTabs')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部显示'));
    await tester.pumpAndSettle();
    expect(container.read(provider).hidden, isEmpty);
    expect(container.read(selectedToolTabProvider), 12);
    await tester.tap(_railIcon(CupertinoIcons.ellipsis));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate((w) => w is PopupMenuItem<int> && w.value == 2),
      findsOneWidget,
    );
  });

  testWidgets('仅显示在线工具时，离线暂用概览，重连回到原工具且保留布局', (tester) async {
    await _pumpDashboard(tester, size: const Size(1200, 900), selectedTool: 0);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PrimaryRail)),
    );
    final provider = deviceTabsProvider(PlatformDistributionType.android);
    final tabs = container.read(provider.notifier);
    final registry = container.read(deviceRegistryProvider.notifier);
    final router = container.read(appRouterProvider);
    String path() => router.routeInformationProvider.value.uri.path;
    // 最后隐藏正在浏览的概览，只保留网页调试。
    for (final id in container.read(provider).order.reversed) {
      if (id != 7) await tabs.setVisible(id, false);
    }
    await tester.pumpAndSettle();
    final layout = container.read(provider);
    expect(layout.visible, [7]);
    expect(path(), endsWith('/webpages'));

    registry.state = [_offlineMockRegisteredDevice];
    await tester.pumpAndSettle();
    expect(path(), endsWith('/overview'));
    expect(container.read(selectedToolTabProvider), 0);
    expect(container.read(provider), same(layout));

    registry.state = [_mockRegisteredDevice];
    await tester.pumpAndSettle();
    expect(path(), endsWith('/webpages'));
    expect(container.read(selectedToolTabProvider), 7);
    expect(container.read(provider), same(layout));
    expect(tester.takeException(), isNull);
  });
}
