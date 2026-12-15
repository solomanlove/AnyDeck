import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/theme/app_theme.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/features/overview/controller/device_tabs_controller.dart';
import 'package:any_deck/features/overview/model/platform_distribution_type.dart';
import 'package:any_deck/features/overview/settings/device_tab_settings.dart';
import 'package:any_deck/features/overview/settings/settings_item.dart';
import 'package:any_deck/features/overview/settings/settings_workspace.dart';
import 'package:any_deck/features/overview/widget/device_tab_menu.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 以真实设置分类和搜索框装配编辑器，不启动主窗口或设备服务。
Future<ProviderContainer> _pumpSettings(
  WidgetTester tester, {
  String language = 'zh',
  Brightness brightness = Brightness.light,
  Size size = const Size(1200, 1000),
  DiscoveredDevice? device,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final container = ProviderContainer.test();
  if (device != null) {
    container.read(selectedDeviceProvider.notifier).select(device);
  }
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
        theme: buildAppTheme(brightness, themeColor: AppThemeColor.pink),
        home: Scaffold(
          body: Builder(
            builder: (context) => SettingsWorkspace(
              items: [
                const SettingsItem(
                  id: 'general',
                  category: SettingsCategory.general,
                  section: 'General',
                  title: 'General',
                  child: SizedBox(),
                ),
                deviceTabSettingsItem(context),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Finder _row(int id) => find.byKey(ValueKey('device-tab-row-$id'));

Finder _toggle(int id) =>
    find.descendant(of: _row(id), matching: find.byType(CupertinoSwitch));

Future<void> _openTabs(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('settings-nav-deviceTabs')));
  await tester.pumpAndSettle();
}

void main() {
  const android = PlatformDistributionType.android;
  const harmony = PlatformDistributionType.harmony;
  const ios = PlatformDistributionType.ios;

  testWidgets('离线设置按系统独立拖动和显隐，显示全部与恢复默认分别生效', (tester) async {
    final container = await _pumpSettings(tester);
    await _openTabs(tester);
    expect(find.text('已显示 12 / 12'), findsOneWidget);
    // 轨道缩至 75%，原来点击区域的边缘仍能切换。
    final toggle = _toggle(1);
    final box = tester.renderObject<RenderBox>(toggle);
    final transform = box.getTransformTo(null);
    expect(transform.entry(0, 0), closeTo(0.75, 0.001));
    expect(transform.entry(1, 1), closeTo(0.75, 0.001));
    await tester.tapAt(
      tester.getCenter(toggle) - Offset(box.size.width * 0.44, 0),
    );
    await tester.pumpAndSettle();
    expect(container.read(deviceTabsProvider(android)).hidden, {1});
    final grip = find.descendant(
      of: _row(1),
      matching: find.byIcon(Icons.drag_indicator),
    );
    final delta = tester.getCenter(_row(6)).dy - tester.getCenter(_row(1)).dy;
    // 连续经过各行中点，让 Flutter 在拖动途中为目标位置腾出空间。
    final mouse = await tester.startGesture(
      tester.getCenter(grip),
      kind: PointerDeviceKind.mouse,
    );
    for (var step = 0; step < 8; step++) {
      await mouse.moveBy(Offset(0, delta / 8));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await mouse.up();
    await tester.pumpAndSettle();
    expect(container.read(deviceTabsProvider(android)).order.take(4), [
      0,
      2,
      6,
      1,
    ]);
    await tester.tap(find.text('HarmonyOS'));
    await tester.pumpAndSettle();
    expect(find.text('已显示 11 / 11'), findsOneWidget);
    expect(_row(15), findsNothing);
    await tester.tap(_toggle(0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('iOS'));
    await tester.pumpAndSettle();
    expect(find.text('已显示 8 / 8'), findsOneWidget);
    expect(_row(5), findsNothing);
    expect(find.text('截图'), findsOneWidget);
    await tester.tap(_toggle(2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Android'));
    await tester.pumpAndSettle();
    expect(tester.widget<CupertinoSwitch>(_toggle(1)).value, isFalse);
    await tester.tap(find.text('全部显示'));
    await tester.pumpAndSettle();
    expect(container.read(deviceTabsProvider(android)).visible.take(4), [
      0,
      2,
      6,
      1,
    ]);
    await tester.tap(find.text('恢复默认'));
    await tester.pumpAndSettle();
    expect(container.read(deviceTabsProvider(android)).isDefault, isTrue);
    expect(container.read(deviceTabsProvider(harmony)).hidden, {0});
    expect(container.read(deviceTabsProvider(ios)).hidden, {2});
    expect(container.read(selectedDeviceProvider), isNull);
  });

  testWidgets('跟随已选 iPhone，最后一个开关禁用，重新显示后可继续隐藏', (tester) async {
    final container = await _pumpSettings(
      tester,
      language: 'en',
      brightness: Brightness.dark,
      device: const DiscoveredDevice(id: 'ios', status: 'device', isIos: true),
    );
    await _openTabs(tester);
    final provider = deviceTabsProvider(ios);
    expect(find.text('8 of 8 visible'), findsOneWidget);
    for (final id in container.read(provider).order.skip(1)) {
      await tester.tap(_toggle(id));
      await tester.pumpAndSettle();
    }
    expect(find.text('1 of 8 visible'), findsOneWidget);
    expect(tester.widget<CupertinoSwitch>(_toggle(0)).onChanged, isNull);
    expect(find.byTooltip('Keep at least one tab visible'), findsOneWidget);
    await tester.tap(_toggle(9));
    await tester.pumpAndSettle();
    await tester.tap(_toggle(0));
    await tester.pumpAndSettle();
    expect(container.read(provider).visible, [9]);
    expect(tester.widget<CupertinoSwitch>(_toggle(9)).onChanged, isNull);
    expect(
      tester.widget<CupertinoSwitch>(_toggle(9)).activeTrackColor,
      AppThemeColor.pink.color,
    );
  });

  testWidgets('切换设备系统更新编辑目标，同平台刷新保留手选平台', (tester) async {
    final container = await _pumpSettings(tester);
    await _openTabs(tester);
    final selection = container.read(selectedDeviceProvider.notifier);
    const phone = DiscoveredDevice(
      id: 'phone',
      status: 'device',
      isHarmony: true,
    );
    selection.select(phone);
    await tester.pumpAndSettle();
    expect(find.text('已显示 11 / 11'), findsOneWidget);
    await tester.tap(find.text('iOS'));
    await tester.pumpAndSettle();
    selection.select(
      const DiscoveredDevice(id: 'phone', status: 'offline', isHarmony: true),
    );
    await tester.pumpAndSettle();
    expect(find.text('已显示 8 / 8'), findsOneWidget);
    selection.select(const DiscoveredDevice(id: 'phone', status: 'device'));
    await tester.pumpAndSettle();
    expect(find.text('已显示 12 / 12'), findsOneWidget);
  });

  for (final language in ['zh', 'en']) {
    testWidgets('窄窗大字号可搜索、切平台和滚动，弹窗可关闭 $language', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pumpSettings(
        tester,
        language: language,
        size: const Size(320, 620),
        brightness: Brightness.dark,
      );
      final search = find.byKey(const ValueKey('settings-search'));
      await tester.enterText(
        search,
        language == 'zh' ? '鸿蒙 排序' : 'ios sidebar',
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('settings-result-deviceTabs')),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('iOS'));
      await tester.pumpAndSettle();
      final list = find.byKey(const ValueKey('device-tabs-ios'));
      await tester.drag(list, const Offset(0, -700));
      await tester.pumpAndSettle();
      expect(_toggle(9).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      showDeviceTabDialog(tester.element(list), harmony);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      await tester.tap(find.byTooltip(language == 'zh' ? '关闭' : 'Close'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
