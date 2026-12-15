import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/router/app_router.dart';
import 'package:any_deck/app/settings/app_settings_controller.dart';
import 'package:any_deck/app/theme/app_theme.dart';
import 'package:any_deck/app/widget/settings_group.dart';
import 'package:any_deck/app/window/mirror/mirror_input_sync_button.dart';
import 'package:any_deck/app/window/mirror/mirror_toolbar_button.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_adb_service.dart';
import 'support/dashboard_test_environment.dart';
import 'support/shortcut_test_fixture.dart';

/// 保留设置读取和真实 MethodChannel 处理，跳过接收端设备探测。
class _LoadedSettings extends AppSettingsController {
  @override
  Future<void> ensureReceiverNames() async {}
}

/// 打开真实设置路由，测试全局搜索与投屏开关。
class _SettingsTab extends ToolTabNotifier {
  @override
  int build() => 12;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final platform = ShortcutPlatformMocks();
  const method = 'update_mirror_input_sync';
  const key = 'settings.mirrorInputSync';
  const channels = MethodChannel('mixin.one/desktop_multi_window/channels');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(platform.setUp);
  tearDown(platform.tearDown);

  ProviderContainer mainWindow() {
    final scope = ProviderContainer(
      overrides: [appSettingsProvider.overrideWith(_LoadedSettings.new)],
    );
    addTearDown(scope.dispose);
    return scope;
  }

  Future<void> deliver(Object? value) async {
    final data = await messenger.handlePlatformMessage(
      channels.name,
      channels.codec.encodeMethodCall(
        MethodCall('methodCall', {
          'channel': 'any_deck/settings_main',
          'method': method,
          'arguments': value,
        }),
      ),
      null,
    );
    if (data != null) channels.codec.decodeEnvelope(data);
  }

  test('加载后默认开启，主窗口修改立即广播，重新启动保留关闭状态', () async {
    final scope = mainWindow();
    final settings = scope.read(appSettingsProvider.notifier);
    expect(scope.read(appSettingsProvider).mirrorInputSync, isFalse);
    await settings.settingsLoaded;
    expect(scope.read(appSettingsProvider).mirrorInputSync, isTrue);
    await settings.setMirrorInputSync(false);
    await settings.setMirrorInputSync(false);
    final updates = platform.channelCalls.where((c) => c['method'] == method);
    expect(updates.single['channel'], 'mixin.one/window_controller/other');
    expect(updates.single['arguments'], isFalse);
    expect((await SharedPreferences.getInstance()).getBool(key), isFalse);
    final next = mainWindow();
    await next.read(appSettingsProvider.notifier).settingsLoaded;
    expect(next.read(appSettingsProvider).mirrorInputSync, isFalse);
    await next
        .read(appSettingsProvider.notifier)
        .setMirrorControlsAlwaysVisible(true);
    expect(next.read(appSettingsProvider).mirrorInputSync, isFalse);
  });

  test('投屏窗口只广播开关值，主窗口收到后不重复写入或转发', () async {
    final main = mainWindow();
    await main.read(appSettingsProvider.notifier).settingsLoaded;
    final child = ProviderContainer(
      overrides: [
        appSettingsProvider.overrideWith(ShortcutTestSettings.new),
        windowIdProvider.overrideWithValue('child'),
      ],
    );
    addTearDown(child.dispose);
    final targets = <String>[];
    messenger.setMockMethodCallHandler(channels, (call) async {
      if (call.method != 'invokeMethod') return null;
      final data = call.arguments as Map;
      if (data['method'] != method) return null;
      targets.add(data['channel'] as String);
      expect(data['arguments'], isFalse);
      if (targets.length == 1) await deliver(data['arguments']);
      return null;
    });
    await child.read(appSettingsProvider.notifier).setMirrorInputSync(false);
    expect(child.read(appSettingsProvider).mirrorInputSync, isFalse);
    expect(main.read(appSettingsProvider).mirrorInputSync, isFalse);
    await deliver('true');
    expect(main.read(appSettingsProvider).mirrorInputSync, isFalse);
    await deliver(true);
    expect(main.read(appSettingsProvider).mirrorInputSync, isTrue);
    expect((await SharedPreferences.getInstance()).getBool(key), isFalse);
    expect(targets, [
      'any_deck/settings_main',
      'mixin.one/window_controller/other',
    ]);
  });

  for (final lang in ['zh', 'en']) {
    final l10n = AppLocalizations(Locale(lang));
    testWidgets('设置页搜索拼音或 IME 可定位输入法同步并保存 $lang', (tester) async {
      tester.view.physicalSize = Size(lang == 'zh' ? 1600 : 900, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final scope = ProviderContainer(
        overrides: [
          ...dashboardTestPlatformOverrides(),
          selectedToolTabProvider.overrideWith(_SettingsTab.new),
          adbServiceProvider.overrideWithValue(FakeAdbService()),
          discoveredDevicesProvider.overrideWith(
            (ref) => Stream.value(<DiscoveredDevice>[]),
          ),
          emulatorListProvider.overrideWith((ref) async => []),
          emulatorConnectionsProvider.overrideWith((ref) async => {}),
        ],
      );
      addTearDown(scope.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: scope,
          child: MaterialApp.router(
            routerConfig: scope.read(appRouterProvider),
            locale: Locale(lang),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizationsDelegate(),
              ...GlobalMaterialLocalizations.delegates,
            ],
            theme: buildAppTheme(
              lang == 'zh' ? Brightness.light : Brightness.dark,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('settings-search')),
        lang == 'zh' ? '拼音' : 'IME',
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('settings-result-mirrorInputSync')),
      );
      await tester.pumpAndSettle();
      final row = find.widgetWithText(
        SettingsControlRow,
        l10n.t('mirrorInputSync'),
      );
      final toggle = find.descendant(
        of: row,
        matching: find.byType(CupertinoSwitch),
      );
      expect(tester.widget<CupertinoSwitch>(toggle).value, isTrue);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<CupertinoSwitch>(toggle).value, isFalse);
      expect((await SharedPreferences.getInstance()).getBool(key), isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('投屏输入法提示区分 Android 与鸿蒙，按钮状态跟随开关 $lang', (tester) async {
      final scope = ProviderContainer(
        overrides: [appSettingsProvider.overrideWith(ShortcutTestSettings.new)],
      );
      addTearDown(scope.dispose);
      await tester.pumpWidget(
        shortcutTestApp(
          container: scope,
          language: lang,
          brightness: Brightness.dark,
          child: const Row(
            children: [
              MirrorInputSyncButton(isHarmony: false),
              MirrorInputSyncButton(isHarmony: true),
            ],
          ),
        ),
      );
      final buttons = find.byType(MirrorToolbarButton);
      final tips = tester
          .widgetList<MirrorToolbarButton>(buttons)
          .map((b) => b.tooltip);
      expect(tips.first, contains(l10n.t('mirrorInputSyncClipboard')));
      expect(tips.last, isNot(contains(l10n.t('mirrorInputSyncClipboard'))));
      expect(tips, everyElement(contains(l10n.t('mirrorInputSyncOn'))));
      await tester.tap(buttons.first);
      await tester.pump();
      expect(find.byIcon(Icons.keyboard_hide_outlined), findsNWidgets(2));
      expect(
        tester.widget<MirrorToolbarButton>(buttons.last).tooltip,
        contains(l10n.t('mirrorInputSyncOff')),
      );
    });
  }
}
