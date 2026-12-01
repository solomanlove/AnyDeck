import 'dart:async';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/router/app_router.dart';
import 'package:any_deck/app/theme/app_theme.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/core/update/anydeck_release.dart';
import 'package:any_deck/core/update/app_update_controller.dart';
import 'package:any_deck/features/widgets/dashboard_update_dialog.dart';
import 'package:any_deck/features/widgets/home_update_prompt.dart';
import 'package:any_deck/features/widgets/update_notice_dot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_adb_service.dart';
import 'support/dashboard_test_environment.dart';
import 'support/shortcut_test_fixture.dart';

/// 测试使用官方 Release 的字段约定，隔离网络与设备扫描。
AnyDeckRelease _release() => AnyDeckRelease.fromJson({
  'tag_name': 'v2.0.0',
  'body': 'Improved device discovery.',
  'assets': [
    {
      'name': 'AnyDeck-macOS-arm64.zip',
      'browser_download_url': 'https://github.com/solomanlove/AnyDeck/releases/download/v2.0.0/AnyDeck-macOS-arm64.zip',
      'size': 42,
      'digest': 'sha256:${'a' * 64}',
    },
  ],
}, Abi.macosArm64);

class _Registry extends DeviceRegistryNotifier {
  @override
  List<RegisteredDevice> build() => [];
}

void main() {
  for (final version in ['2.0.0', '2.1.0', 'offline']) {
    test('首页遇到 $version 静默完成且无提示点', () async {
      final c = AppUpdateController(
        currentVersion: version,
        check: () async {
          if (version == 'offline') throw const HttpException('offline');
          return _release();
        },
      );
      await c.checkOnHome(enabled: () => true);
      expect(c.takeHomePrompt(), isFalse);
      expect(c.newVersion, isNull);
    });
  }

  test('首页自动下载更新，与设置共享进度并等待重启确认', () async {
    final verified = Completer<File>();
    var downloads = 0;
    final c = AppUpdateController(
      currentVersion: '1.0.2',
      check: () async => _release(),
      download: (_, progress) {
        downloads++;
        progress(50);
        return verified.future;
      },
    );
    await c.checkOnHome(enabled: () => true);
    expect(c.takeHomePrompt(), isTrue);
    expect(c.phase, UpdatePhase.downloading);
    expect(c.percent, 50);
    await c.checkForUpdate();
    expect(downloads, 1);
    verified.complete(File('verified-fixture'));
    await Future<void>.delayed(Duration.zero);
    expect(c.phase, UpdatePhase.ready);
    expect(c.takeHomePrompt(), isFalse);
  });

  test('关闭自动更新后首页跳过检查，仍可手动下载', () async {
    var checks = 0;
    final c = AppUpdateController(
      currentVersion: '1.0.2',
      check: () async {
        checks++;
        return _release();
      },
      download: (_, _) async => File('verified-fixture'),
    );
    await c.checkOnHome(enabled: () => false);
    expect(checks, 0);
    expect(c.takeHomePrompt(), isFalse);
    await c.checkForUpdate();
    expect(checks, 1);
    expect(c.phase, UpdatePhase.ready);
  });

  test('查询期间关闭开关会阻止自动下载，再次开启可复用查询结果', () async {
    final api = Completer<AnyDeckRelease>();
    var enabled = true;
    var downloads = 0;
    final c = AppUpdateController(
      currentVersion: '1.0.2',
      check: () => api.future,
      download: (_, _) async {
        downloads++;
        return File('verified-fixture');
      },
    );
    final lookup = c.checkOnHome(enabled: () => enabled);
    enabled = false;
    api.complete(_release());
    await lookup;
    expect(downloads, 0);
    enabled = true;
    await c.checkOnHome(enabled: () => enabled);
    expect(downloads, 1);
  });

  test('首页和手动检查并发时只查询一次、下载一次并抑制重复弹窗', () async {
    final api = Completer<AnyDeckRelease>();
    var checks = 0;
    var downloads = 0;
    final c = AppUpdateController(
      currentVersion: '1.0.2',
      check: () {
        checks++;
        return api.future;
      },
      download: (_, _) async {
        downloads++;
        return File('verified-fixture');
      },
    );
    final futures = [
      c.checkOnHome(enabled: () => true),
      c.checkForUpdate(),
      c.checkForUpdate(),
    ];
    api.complete(_release());
    await Future.wait(futures);
    expect(checks, 1);
    expect(downloads, 1);
    expect(c.phase, UpdatePhase.ready);
    expect(c.takeHomePrompt(), isFalse);
  });

  testWidgets('查询完成时已离开首页，返回后才弹窗且直接使用已查到的附件', (tester) async {
    var lookups = 0;
    var downloads = 0;
    final api = Completer<AnyDeckRelease>();
    final active = ValueNotifier(true);
    addTearDown(active.dispose);
    final controller = AppUpdateController(
      currentVersion: '1.0.2',
      check: () {
        lookups++;
        return api.future;
      },
      download: (_, _) async {
        downloads++;
        return File('verified-fixture');
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [AppLocalizationsDelegate()],
        home: Builder(
          builder: (context) => ValueListenableBuilder<bool>(
            valueListenable: active,
            builder: (_, visible, _) => HomeUpdatePrompt(
              active: visible,
              automaticUpdates: true,
              canPresent: true,
              controller: controller,
              showUpdate: () => showDialog<void>(
                context: context,
                builder: (_) => DashboardUpdateDialog(
                  fromHome: true,
                  controller: controller,
                  quit: () async {},
                  openUri: (_) async => false,
                ),
              ),
              child: const SizedBox(),
            ),
          ),
        ),
      ),
    );
    active.value = false;
    await tester.pump();
    api.complete(_release());
    await tester.pumpAndSettle();
    expect(find.byType(DashboardUpdateDialog), findsNothing);
    active.value = true;
    await tester.pumpAndSettle();
    expect(lookups, 1);
    expect(downloads, 1);
    expect(find.text('Restart and update'), findsOneWidget);
  });

  for (final width in [1280.0, 860.0]) {
    testWidgets('首页提示与三级版本标记 $width', (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final platform = ShortcutPlatformMocks()..setUp();
      addTearDown(platform.tearDown);
      var checks = 0;
      var downloads = 0;
      final updates = AppUpdateController(
        currentVersion: '1.0.2',
        check: () async {
          checks++;
          return _release();
        },
        download: (_, _) async {
          downloads++;
          return File('verified-fixture');
        },
      );
      final container = ProviderContainer(
        overrides: [
          ...dashboardTestPlatformOverrides(),
          appUpdateControllerProvider.overrideWithValue(updates),
          deviceRegistryProvider.overrideWith(_Registry.new),
          discoveredDevicesProvider.overrideWith(
            (ref) => Stream.value(<DiscoveredDevice>[]),
          ),
          adbServiceProvider.overrideWithValue(FakeAdbService()),
        ],
      );
      final router = container.read(appRouterProvider);
      try {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              theme: buildAppTheme(Brightness.light),
              routerConfig: router,
              locale: const Locale('en'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizationsDelegate(),
                ...GlobalMaterialLocalizations.delegates,
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('New version v2.0.0 found'), findsOneWidget);
        expect(find.text('Installed version v1.0.2'), findsOneWidget);
        expect(find.text('Improved device discovery.'), findsOneWidget);
        expect(downloads, 1);
        await tester.tap(find.text('Later'));
        await tester.pumpAndSettle();
        expect(find.byTooltip('New version v2.0.0 found'), findsOneWidget);
        await tester.tap(find.byTooltip('Settings'));
        await tester.pumpAndSettle();
        if (width < 1000) {
          await tester.tap(
            find.byKey(const ValueKey('settings-category-general')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byType(UpdateNoticeDot).last);
        } else {
          await tester.tap(find.byKey(const ValueKey('settings-nav-about')));
        }
        await tester.pumpAndSettle();
        expect(find.byType(UpdateNoticeDot), findsNWidgets(2));
        expect(find.text('New version v2.0.0 found'), findsOneWidget);
        final toggle = find.byKey(const ValueKey('automatic-updates-switch'));
        await tester.ensureVisible(toggle);
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(
          (await SharedPreferences.getInstance()).getBool(
            'settings.automaticUpdates',
          ),
          isFalse,
        );
        router.go('/devices');
        await tester.pumpAndSettle();
        expect(find.byType(DashboardUpdateDialog), findsNothing);
        expect(checks, 1);
        expect(downloads, 1);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await tester.pump(const Duration(seconds: 3));
      }
    });
  }
}
