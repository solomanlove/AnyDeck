import 'dart:async';

import 'package:any_deck/app/settings/app_settings_controller.dart';
import 'package:any_deck/core/adb/adb_environment_service.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:any_deck/core/environment/connection_environment_service.dart';
import 'package:any_deck/core/ios/ios_connection_type.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/features/devices/controller/quick_start_controller.dart';
import 'package:any_deck/features/overview/controller/device_tabs_controller.dart';
import 'package:any_deck/features/overview/model/platform_distribution_type.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/device_context_menu_fixture.dart';

/// 避免测试调用真实工具，并记录启动时是否误触发安装弹窗。
class _MissingAdb extends AdbEnvironmentNotifier {
  bool prompted = false;

  @override
  AdbEnvironmentInfo build() => const AdbEnvironmentInfo(
    status: AdbEnvironmentStatus.missing,
    errorMessage: 'ProcessException: adb --version',
  );

  @override
  Future<void> checkAndPromptIfNeeded(BuildContext context) async {
    prompted = true;
  }
}

class _Tools extends ConnectionEnvironmentNotifier {
  final checked = <TargetPlatformType>[];

  @override
  Future<Map<TargetPlatformType, PlatformEnvironmentInfo>> checkAll() async =>
      state;

  @override
  Future<PlatformEnvironmentInfo> checkPlatform(
    TargetPlatformType platform,
  ) async {
    checked.add(platform);
    final result = state[platform]!.copyWith(status: PlatformToolStatus.ready);
    state = {...state, platform: result};
    return result;
  }
}

void main() {
  final guide = find.byKey(const Key('deviceQuickStart'));
  final help = find.byKey(const Key('quickStartHelp'));
  const stage = 'devices.quickStart.v1';

  test('子窗口不读取设备或写入引导进度', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        windowIdProvider.overrideWithValue('mirror'),
        quickStartProvider.overrideWith(() => QuickStartController(prefs)),
      ],
    );
    addTearDown(container.dispose);
    expect(container.read(quickStartProvider).pending, isFalse);
    expect(container.read(deviceRegistryProvider.exists), isFalse);
    expect(prefs.containsKey(stage), isFalse);
  });

  testWidgets('英文窄窗中可从引导直接打开安装弹窗，检测错误恢复后消失', (tester) async {
    final discovery = StreamController<List<DiscoveredDevice>>();
    addTearDown(discovery.close);
    await withDeviceMenu(
      tester,
      (fixture) async {
        discovery.addError(StateError('device discovery failed'));
        await tester.pumpAndSettle();
        expect(find.textContaining('device discovery failed'), findsOneWidget);
        discovery.add([]);
        await tester.pumpAndSettle();
        expect(find.textContaining('device discovery failed'), findsNothing);
        expect(find.text('ADB Environment Missing'), findsOneWidget);
        expect(find.textContaining('ProcessException'), findsNothing);
        final button = find.text('Install or configure');
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(find.text('Download and Configure'), findsOneWidget);
      },
      devices: const [],
      language: 'en',
      windowSize: const Size(480, 560),
      discoveryStream: discovery.stream,
      quickStartPrefs: {},
      adbEnvironment: _MissingAdb.new,
      environment: _Tools.new,
    );
  });

  testWidgets('启动时设备已连接，断开并重连后不重复推荐', (tester) async {
    await withDeviceMenu(
      tester,
      (fixture) async {
        expect(guide, findsNothing);
        expect(find.text('知道了'), findsOneWidget);
        expect(find.byKey(const Key('start-action-mirror')), findsOneWidget);
        fixture.registry.disconnect(deviceMenuAndroid.id);
        await tester.pumpAndSettle();
        fixture.registry.state = [deviceMenuAndroid];
        await tester.pumpAndSettle();
        expect(find.text('知道了'), findsNothing);
      },
      devices: const [deviceMenuAndroid],
      quickStartPrefs: {},
    );
  });

  testWidgets('推荐尊重已隐藏的工具，概览按实际设备路由打开', (tester) async {
    await withDeviceMenu(
      tester,
      (fixture) async {
        await fixture.container
            .read(deviceTabsProvider(PlatformDistributionType.android).notifier)
            .setVisible(2, false);
        fixture.registry.state = [deviceMenuAndroid];
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('start-action-apps')), findsNothing);
        await tester.tap(find.byKey(const Key('start-action-overview')));
        await tester.pumpAndSettle();
        expect(
          fixture.router.routeInformationProvider.value.uri.path,
          '/devices/device-a/overview',
        );
      },
      devices: const [],
      quickStartPrefs: {},
    );
  });

  testWidgets('首次使用可切换平台、查看教程，缺少 ADB 时不叠加弹窗', (tester) async {
    final adb = _MissingAdb();
    final tools = _Tools();
    await withDeviceMenu(
      tester,
      (fixture) async {
        expect(guide, findsOneWidget);
        expect(adb.prompted, isFalse);
        expect(find.text('未检测到 ADB 环境'), findsOneWidget);
        expect(find.textContaining('ProcessException'), findsNothing);
        expect(find.text('安装或配置'), findsOneWidget);
        await tester.tap(find.text('查看教程'));
        await tester.pumpAndSettle();
        expect(find.textContaining('关于手机'), findsOneWidget);
        for (final label in ['HarmonyOS', 'iOS', 'HarmonyOS']) {
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
          expect(find.text('环境已就绪'), findsOneWidget);
          expect(
            find.text('无线连接'),
            label == 'iOS' ? findsNothing : findsOneWidget,
          );
        }
        expect(tools.checked, [
          TargetPlatformType.harmony,
          TargetPlatformType.ios,
        ]);
        await tester.enterText(
          find.byKey(const Key('deviceListSearch')),
          'abc',
        );
        await tester.pumpAndSettle();
        expect(guide, findsNothing);
        await tester.tap(find.byKey(const Key('deviceResetFilters')));
        await tester.pumpAndSettle();
        expect(guide, findsOneWidget);
        await tester.tap(find.byTooltip('关闭').first);
        await tester.pumpAndSettle();
        expect(guide, findsNothing);
        expect(
          (await SharedPreferences.getInstance()).getString(stage),
          'dismissed',
        );
        await tester.tap(help);
        await tester.pumpAndSettle();
        expect(find.text('欢迎使用 AnyDeck'), findsOneWidget);
        expect(fixture.container.read(quickStartProvider).pending, isFalse);
      },
      devices: const [],
      quickStartPrefs: {},
      adbEnvironment: () => adb,
      environment: () => tools,
    );
  });

  testWidgets('未授权、离线、上线依次切换，首次推荐直达文件管理', (tester) async {
    await withDeviceMenu(
      tester,
      (fixture) async {
        expect(find.text('等待设备授权'), findsOneWidget);
        fixture.registry.state = [deviceMenuOffline];
        await tester.pumpAndSettle();
        expect(find.text('重新连接'), findsOneWidget);
        fixture.registry.state = [deviceMenuAndroid];
        await tester.pumpAndSettle();
        expect(guide, findsNothing);
        expect(find.text('知道了'), findsOneWidget);
        expect(
          (await SharedPreferences.getInstance()).getString(stage),
          'completed',
        );
        await tester.tap(find.byKey(const Key('start-action-files')));
        await tester.pumpAndSettle();
        expect(
          fixture.router.routeInformationProvider.value.uri.path,
          '/devices/device-a/files',
        );
      },
      devices: [deviceMenuOffline.copyWith(status: 'unauthorized')],
      quickStartPrefs: {
        stage: 'pending',
        'devices.history': ['device-offline'],
      },
    );
  });

  testWidgets('英文暗色窄窗可滚动，网络 iOS 不推荐 USB 投屏，确认后不再出现', (tester) async {
    await withDeviceMenu(
      tester,
      (fixture) async {
        expect(find.text('Welcome to AnyDeck'), findsOneWidget);
        await tester.ensureVisible(find.text('Connect wirelessly'));
        await tester.pumpAndSettle();
        fixture.registry.state = [
          deviceMenuIos.copyWith(
            iosConnectionTypes: {IosConnectionType.network},
          ),
        ];
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('start-action-mirror')), findsNothing);
        expect(find.byKey(const Key('start-action-overview')), findsOneWidget);
        await tester.tap(find.text('Got it'));
        await tester.pumpAndSettle();
        fixture.registry.state = [deviceMenuAndroid];
        await tester.pumpAndSettle();
        expect(find.text('Got it'), findsNothing);
      },
      devices: const [],
      quickStartPrefs: {},
      language: 'en',
      brightness: Brightness.dark,
      windowSize: const Size(480, 560),
    );
  });

  for (final prefs in <Map<String, Object>>[
    {
      'devices.history': ['old'],
    },
    {stage: 'completed'},
    {stage: 'dismissed'},
  ]) {
    testWidgets('已有历史或保存进度时不自动引导 $prefs', (tester) async {
      await withDeviceMenu(
        tester,
        (fixture) async {
          expect(guide, findsNothing);
          expect(help, findsOneWidget);
          fixture.registry.state = [deviceMenuAndroid];
          await tester.pumpAndSettle();
          expect(find.text('知道了'), findsNothing);
        },
        devices: const [],
        quickStartPrefs: prefs,
      );
    });
  }
}
