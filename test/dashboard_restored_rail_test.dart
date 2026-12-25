import 'package:any_deck/app/config/build_features.dart';
import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/settings/app_settings.dart';
import 'package:any_deck/app/settings/app_settings_controller.dart';
import 'package:any_deck/app/theme/app_icon.dart';
import 'package:any_deck/app/theme/app_navigation_icons.dart';
import 'package:any_deck/app/theme/app_theme.dart';
import 'package:any_deck/app/widget/app_asset_image.dart';
import 'package:any_deck/app/widget/app_navigation_item.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/mcp/models/mcp_server_config.dart';
import 'package:any_deck/core/nearby_share/harmony_share_service.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/features/console/controller/console_dock_controller.dart';
import 'package:any_deck/features/dashboard_screen.dart';
import 'package:any_deck/features/harmony_share/controller/harmony_share_providers.dart';
import 'package:any_deck/features/mcp/controller/mcp_server_controller.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 只隔离设备发现及服务启动，侧栏仍使用真实导航与控制台状态。
class _Registry extends DeviceRegistryNotifier {
  @override
  List<RegisteredDevice> build() => [];

  /// 模拟断线时注册表仍保留设备的 SDK 版本。
  void updatePhone(String status, {int sdk = 33}) {
    state = [
      RegisteredDevice(
        id: _phone.id,
        status: status,
        isOnline: status == 'device',
        sdkVersion: sdk,
      ),
    ];
  }
}

class _Mcp extends McpServerNotifier {
  @override
  McpServerState build() => const McpServerState(
    isRunning: false,
    statusText: '',
    config: McpServerConfig(),
    registeredTools: [],
  );

  void setRunning(bool value) => state = state.copyWith(isRunning: value);
}

class _Share extends ChangeNotifier implements HarmonyShareService {
  @override
  bool get enabled => false;
  @override
  bool get scanning => false;
  @override
  bool get busy => false;
  @override
  String? get error => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Settings extends AppSettingsController {
  @override
  AppSettings build() => const AppSettings();

  @override
  Future<void> setMirrorAudioEnabled(bool value, {bool broadcast = true}) async {
    state = state.copyWith(mirrorAudioEnabled: value);
  }
}

const _phone = DiscoveredDevice(id: 'rail-android', status: 'device');

const _device = DiscoveredDevice(
  id: 'restored-rail-iphone',
  model: 'AnyDeck iPhone',
  status: 'device',
  isIos: true,
);

class _Selection extends SelectedDeviceNotifier {
  @override
  DiscoveredDevice? build() => _device;
}

/// 建立独立侧栏装配，测试不启动真实网络、原生设置同步或硬件探测。
ProviderContainer _container({bool selectedDevice = false}) {
  final share = _Share();
  final container = ProviderContainer(
    overrides: [
      deviceRegistryProvider.overrideWith(_Registry.new),
      deviceOverviewProvider(_phone.id)
          .overrideWith((ref) => const Stream.empty()),
      cachedDeviceOverviewProvider(_phone.id).overrideWith((ref) async => null),
      runningEmulatorCountsProvider.overrideWithValue(noRunningEmulators),
      mcpServerProvider.overrideWith(_Mcp.new),
      harmonyShareServiceProvider.overrideWithValue(share),
      appSettingsProvider.overrideWith(_Settings.new),
      if (selectedDevice) selectedDeviceProvider.overrideWith(_Selection.new),
    ],
  );
  addTearDown(container.dispose);
  addTearDown(share.dispose);
  return container;
}

Future<void> _pumpRail(
  WidgetTester tester, {
  required ProviderContainer container,
  required String language,
  required ThemeData theme,
  DiscoveredDevice? device,
  bool receiverRunning = false,
}) async {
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
        theme: theme,
        home: Scaffold(
          body: Row(
            children: [
              PrimaryRail(
                selectedDevice: device,
                isAirplayReceiverRunning: receiverRunning,
              ),
              const Expanded(child: SizedBox()),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _entry(AppLocalizations l10n, String key) => find.byTooltip(l10n.t(key));

Finder _entryIcon(AppLocalizations l10n, String key, IconData icon) =>
    find.descendant(of: _entry(l10n, key), matching: find.byIcon(icon));

void main() {
  testWidgets('设备名旁红点只在支持音频转发的设备在线且开关开启时显示', (tester) async {
    tester.view.physicalSize = const Size(1200, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = _container();
    container.read(selectedToolTabProvider.notifier).select(0);
    final registry = container.read(deviceRegistryProvider.notifier) as _Registry;
    final settings = container.read(appSettingsProvider.notifier);
    final indicator = find.byTooltip('音频转发中');
    registry.updatePhone('device');
    await settings.setMirrorAudioEnabled(true);
    await _pumpRail(
      tester,
      container: container,
      language: 'zh',
      theme: buildAppTheme(Brightness.light),
      device: _phone,
    );
    expect(indicator, findsOneWidget);

    // 选中设备仍保留旧状态，红点需要跟随头像使用最新的注册表状态。
    for (final status in ['offline', 'unauthorized']) {
      registry.updatePhone(status);
      await tester.pumpAndSettle();
      expect(indicator, findsNothing);
    }
    registry.updatePhone('device');
    await tester.pumpAndSettle();
    expect(indicator, findsOneWidget);
    await settings.setMirrorAudioEnabled(false);
    await tester.pumpAndSettle();
    expect(indicator, findsNothing);
    registry.updatePhone('device', sdk: 29);
    await settings.setMirrorAudioEnabled(true);
    await tester.pumpAndSettle();
    expect(indicator, findsNothing);
  });

  for (final language in ['zh', 'en']) {
    for (final brightness in Brightness.values) {
      for (final width in [320.0, 999.0, 1000.0, 1400.0]) {
        testWidgets('原侧栏宽度边界、品牌与导航组件 $language $brightness $width', (
          tester,
        ) async {
          tester.view.physicalSize = Size(width, 950);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final container = _container();
          final l10n = AppLocalizations(Locale(language));
          final theme = buildAppTheme(
            brightness,
            themeColor: AppThemeColor.pink,
          );
          await _pumpRail(
            tester,
            container: container,
            language: language,
            theme: theme,
          );

          final isWide = width >= 1000;
          final rail = find.byType(PrimaryRail);
          expect(tester.getSize(rail).width, isWide ? 180 : 76);
          final logo = find.byWidgetPredicate(
            (widget) =>
                widget is Image &&
                widget.image == const AssetImage(AppIcons.appLogo),
          );
          expect(logo, findsOneWidget);
          expect(tester.getSize(logo).width, isWide ? 36 : 50);
          expect(
            find.byKey(const ValueKey('app-identity-labels')),
            isWide ? findsOneWidget : findsNothing,
          );

          // 固定旧图标与公共导航项，防止管理页再次引入另一套侧栏。
          final entries = {
            'devices': Icons.devices,
            'emulators': CupertinoIcons.device_desktop,
            'receiverCenter': Icons.cast_connected_rounded,
            if (AnyDeckBuildFeatures.shareCore)
              'harmonyShareTitle': Icons.share_rounded,
            'systemVersions': Icons.layers_outlined,
            'wanAndroid': CupertinoIcons.question_circle,
            'aiMcp': CupertinoIcons.sparkles,
            'console': CupertinoIcons.doc_plaintext,
            'settings': CupertinoIcons.settings,
          };
          for (final entry in entries.entries) {
            expect(_entry(l10n, entry.key), findsOneWidget);
            final icon = _entryIcon(l10n, entry.key, entry.value);
            expect(tester.getSize(icon), const Size.square(24));
            final navigation = find.descendant(
              of: _entry(l10n, entry.key),
              matching: find.byType(AppNavigationItem),
            );
            expect(navigation, isWide ? findsOneWidget : findsNothing);
            if (!isWide) {
              expect(
                find.descendant(
                  of: _entry(l10n, entry.key),
                  matching: find.byType(IconButton),
                ),
                findsOneWidget,
              );
            }
          }
          final active = tester.widget<Icon>(
            _entryIcon(l10n, 'devices', Icons.devices),
          );
          expect(active.color, theme.colorScheme.primary);
          expect(
            tester.getTopLeft(_entry(l10n, 'console')).dy,
            lessThan(tester.getTopLeft(_entry(l10n, 'settings')).dy),
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }

      for (final width in [320.0, 1200.0]) {
        testWidgets('低高度折叠工具，服务状态与底部入口保留 $language $brightness $width', (
          tester,
        ) async {
          tester.view.physicalSize = Size(width, 500);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final container = _container();
          final mcp = container.read(mcpServerProvider.notifier) as _Mcp;
          mcp.setRunning(true);
          final l10n = AppLocalizations(Locale(language));
          final theme = buildAppTheme(brightness);
          await _pumpRail(
            tester,
            container: container,
            language: language,
            theme: theme,
          );

          final railRect = tester.getRect(find.byType(PrimaryRail));
          double? previousCenterY;
          for (final key in ['wanAndroid', 'aiMcp', 'console', 'settings']) {
            final button = find.descendant(
              of: _entry(l10n, key),
              matching: find.byType(
                width < 1000 ? IconButton : AppNavigationItem,
              ),
            );
            final rect = tester.getRect(button);
            // 即使显示服务状态点，底部入口也保持展开侧栏的高度与中心间距。
            expect(rect.height, 44);
            if (previousCenterY != null) {
              expect(rect.center.dy - previousCenterY, 52);
            }
            previousCenterY = rect.center.dy;
            expect(railRect.contains(rect.center), isTrue);
            expect(rect.bottom, lessThanOrEqualTo(500));
          }
          final status = find.descendant(
            of: _entry(l10n, 'aiMcp'),
            matching: find.byTooltip(l10n.t('navigationServiceRunning')),
          );
          expect(status, findsOneWidget);
          final dot = tester.widget<Container>(
            find.descendant(of: status, matching: find.byType(Container)),
          );
          expect(
            (dot.decoration as BoxDecoration).color,
            theme.colorScheme.primary,
          );
          expect(find.byIcon(Icons.layers_outlined), findsNothing);
          expect(tester.getSize(find.byType(PopupMenuButton<int>)).height, 44);
          expect(
            tester.getSize(find.byIcon(CupertinoIcons.ellipsis)),
            const Size.square(24),
          );
          await tester.tap(_entry(l10n, 'moreTools'));
          await tester.pumpAndSettle();
          final versions = find.byWidgetPredicate(
            (widget) => widget is PopupMenuItem<int> && widget.value == -5,
          );
          expect(versions, findsOneWidget);
          expect(tester.widget<PopupMenuItem<int>>(versions).enabled, isTrue);
          expect(
            tester.getSize(find.byIcon(Icons.layers_outlined)),
            const Size.square(20),
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(versions, findsNothing);
          expect(status, findsOneWidget);
          mcp.setRunning(false);
          await tester.pumpAndSettle();
          expect(status, findsNothing);
          expect(_entry(l10n, 'console'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }
    }
  }

  testWidgets('窄栏刚好放下第三项工具时将它移出更多菜单', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 500);
    addTearDown(tester.view.reset);
    await _pumpRail(
      tester,
      container: _container(),
      language: 'zh',
      theme: buildAppTheme(Brightness.light),
    );
    const l10n = AppLocalizations(Locale('zh'));
    final firstTool = tester.getRect(_entry(l10n, 'devices'));
    final railBottom = tester.getBottomLeft(find.byType(PrimaryRail)).dy;
    final bottomGap =
        railBottom - tester.getBottomLeft(_entry(l10n, 'settings')).dy;
    // 从已渲染侧栏量出平台留白，再为「更多功能」与四项底部工具留出空间。
    final exactHeight =
        firstTool.top + firstTool.height * 3 + 48 + 4 * 52 + bottomGap;
    final thirdTool = _entry(l10n, 'receiverCenter');
    tester.view.physicalSize = Size(320, exactHeight - 1);
    await tester.pumpAndSettle();
    expect(_entry(l10n, 'emulators'), findsOneWidget);
    expect(thirdTool, findsNothing);

    tester.view.physicalSize = Size(320, exactHeight);
    await tester.pumpAndSettle();
    expect(thirdTool.hitTestable(), findsOneWidget);
    expect(_entry(l10n, 'moreTools').hitTestable(), findsOneWidget);
    expect(_entry(l10n, 'settings').hitTestable(), findsOneWidget);
  });

  for (final width in [320.0, 1200.0]) {
    testWidgets('原侧栏控制台开关保留选中设备、应用与工具 $width', (tester) async {
      tester.view.physicalSize = Size(width, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = _container(selectedDevice: true);
      container.read(selectedToolTabProvider.notifier).select(0);
      container.read(selectedAppPackageProvider.notifier).state =
          'com.anydeck.sample';
      await _pumpRail(
        tester,
        container: container,
        language: 'zh',
        theme: buildAppTheme(Brightness.light),
        device: _device,
      );
      final railElement = tester.element(find.byType(PrimaryRail));
      // 设备品牌、返回箭头和工具图标在两种侧栏宽度下沿用展开时的尺寸。
      final brand = find.byWidgetPredicate(
        (widget) =>
            widget is AppAssetImage && widget.assetName == AppIcons.apple,
      );
      expect(tester.getSize(brand), const Size.square(36));
      if (width < 1000) {
        final target = find.ancestor(
          of: brand,
          matching: find.byType(GestureDetector),
        ).first;
        expect(tester.getSize(target), const Size.square(50));
        expect(tester.getCenter(brand), tester.getCenter(target));
        expect(target.hitTestable(at: Alignment.centerLeft), findsOneWidget);
      }
      expect(
        tester.getSize(find.byIcon(Icons.arrow_back)),
        const Size.square(18),
      );
      expect(
        tester.getSize(find.byIcon(AppNavigationIcons.overview)),
        const Size.square(24),
      );
      for (final isOpen in [true, false]) {
        await tester.tap(find.byTooltip('控制台'));
        await tester.pumpAndSettle();
        expect(container.read(consoleDockProvider).isOpen, isOpen);
        expect(container.read(selectedDeviceProvider), same(_device));
        expect(container.read(selectedToolTabProvider), 0);
        expect(
          container.read(selectedAppPackageProvider),
          'com.anydeck.sample',
        );
        expect(tester.element(find.byType(PrimaryRail)), same(railElement));
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
