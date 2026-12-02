import 'dart:async';

import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/theme/app_theme.dart';
import 'package:any_deck/app/widget/app_toast.dart';
import 'package:any_deck/core/emulator/harmony/deveco_emulator.dart';
import 'package:any_deck/core/emulator/harmony/deveco_emulator_providers.dart';
import 'package:any_deck/core/emulator/harmony/deveco_emulator_service.dart';
import 'package:any_deck/core/environment/connection_environment_service.dart';
import 'package:any_deck/core/process/host_platform_service.dart';
import 'package:any_deck/core/providers/modules/service_providers.dart';
import 'package:any_deck/features/devices/widgets/deveco_emulators_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 模拟外部应用探测和唤起，用请求计数验证 UI 触发时机。
class _StudioService extends DevEcoEmulatorService {
  _StudioService({required this.detect, super.platform = TargetPlatform.macOS});

  final Future<String?> Function() detect;
  final stateRequests = <(String, String, bool)>[];
  final stateResult = Completer<bool>();
  final openResult = Completer<bool>();
  final openedPaths = <String?>[];
  var detectionCount = 0;

  @override
  Future<bool> setRunning(String cli, String name, {required bool running}) {
    stateRequests.add((cli, name, running));
    return stateResult.future;
  }

  @override
  Future<String?> findDevEcoStudio() {
    detectionCount++;
    return detect();
  }

  @override
  Future<bool> openDevEcoStudio({String? appPath}) {
    openedPaths.add(appPath);
    return openResult.future;
  }
}

class _BrowserLauncher extends HostPlatformService {
  final openedUris = <Uri>[];

  @override
  Future<bool> openWebUri(Uri uri) async {
    openedUris.add(uri);
    return true;
  }
}

/// 通过实际 HarmonyOS 标签内容测试空态，隔离文件扫描与系统启动。
Future<void> _pumpView(
  WidgetTester tester, {
  required _StudioService service,
  required _BrowserLauncher browser,
  required Future<List<DevEcoEmulator>> Function() scan,
  String? cliPath,
  String language = 'zh',
  Brightness brightness = Brightness.light,
  Size viewport = const Size(320, 450),
}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = viewport;
  addTearDown(tester.view.reset);
  addTearDown(AppToast.dismiss);
  return tester.pumpWidget(
    ProviderScope(
      overrides: [
        devecoEmulatorServiceProvider.overrideWithValue(service),
        devecoEmulatorsProvider.overrideWith(
          (ref) async => DevEcoEmulatorInventory(await scan(), cliPath: cliPath),
        ),
        hostPlatformServiceProvider.overrideWithValue(browser),
      ],
      child: MaterialApp(
        locale: Locale(language),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizationsDelegate(),
          ...GlobalMaterialLocalizations.delegates,
        ],
        theme: buildAppTheme(brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(1.6)),
          child: child!,
        ),
        home: const Scaffold(body: DevecoEmulatorsView()),
      ),
    ),
  );
}

void main() {
  for (final (language, brightness, title, download) in [
    ('zh', Brightness.light, '未检测到 DevEco Studio', '下载 DevEco Studio'),
    (
      'en',
      Brightness.dark,
      'DevEco Studio not detected',
      'Download DevEco Studio',
    ),
  ]) {
    testWidgets('无 DevEco Studio 时提供官方下载入口 $language', (tester) async {
      final scan = Completer<List<DevEcoEmulator>>();
      final detection = Completer<String?>();
      final service = _StudioService(detect: () => detection.future);
      final browser = _BrowserLauncher();
      await _pumpView(
        tester,
        service: service,
        browser: browser,
        scan: () => scan.future,
        language: language,
        brightness: brightness,
      );

      expect(service.detectionCount, 0);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
      scan.complete([]);
      await tester.pump();
      expect(service.detectionCount, 1);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);

      detection.complete(null);
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      final action = find.widgetWithText(FilledButton, download);
      expect(action, findsOneWidget);
      expect(find.byType(FilledButton), findsOneWidget);
      expect(browser.openedUris, isEmpty);
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(browser.openedUris, [
        Uri.parse(ConnectionEnvironmentService.devecoStudioDownloadUrl),
      ]);
      expect(service.openedPaths, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('使用已检测的应用路径，打开失败后重新探测', (tester) async {
    String? detectedApp = '/Applications/Developer Tools/DevEco Studio.app';
    final service = _StudioService(detect: () async => detectedApp);
    final browser = _BrowserLauncher();
    await _pumpView(
      tester,
      service: service,
      browser: browser,
      scan: () async => [],
    );
    await tester.pumpAndSettle();

    expect(find.text('未发现本地 HarmonyOS 模拟器'), findsOneWidget);
    expect(find.textContaining('Tools → Device Manager'), findsOneWidget);
    final action = find.widgetWithText(FilledButton, '打开 DevEco Studio');
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pump();
    expect(tester.widget<FilledButton>(action).onPressed, isNull);
    expect(service.openedPaths, [detectedApp]);

    detectedApp = null;
    service.openResult.complete(false);
    await tester.pumpAndSettle();
    expect(find.text('无法打开 DevEco Studio，正在重新检测安装状态。'), findsOneWidget);
    expect(service.detectionCount, 2);
    expect(action, findsNothing);
    expect(
      find.widgetWithText(FilledButton, '下载 DevEco Studio'),
      findsOneWidget,
    );
    expect(browser.openedUris, isEmpty);
  });

  testWidgets('仅装 CLI 且没有实例时显示创建指引，刷新后展示实例', (tester) async {
    final service = _StudioService(detect: () async => null);
    var refresh = false;
    await _pumpView(
      tester,
      service: service,
      browser: _BrowserLauncher(),
      viewport: const Size(800, 700),
      cliPath: '/tools/Emulator',
      scan: () async => [
        if (refresh)
          const DevEcoEmulator(
            name: 'Test Phone',
            apiVersion: '26',
            deviceType: 'phone',
            state: 'Stopped',
          ),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Emulator -create'), findsOneWidget);
    expect(find.text('下载 DevEco Studio'), findsNothing);
    refresh = true;
    await tester.tap(find.widgetWithText(FilledButton, '刷新'));
    await tester.pumpAndSettle();
    expect(find.text('Test Phone'), findsOneWidget);
    expect(find.byTooltip('打开 DevEco Studio'), findsNothing);
    expect(service.detectionCount, 0);
  });

  for (final running in [true, false]) {
    testWidgets('CLI 实例从工具栏提交${running ? "启动" : "停止"}并刷新', (tester) async {
      final service = _StudioService(detect: () async => null);
      var wasRunning = !running;
      const cli = '/tools/Emulator';
      await _pumpView(
        tester,
        service: service,
        browser: _BrowserLauncher(),
        viewport: const Size(850, 700),
        cliPath: cli,
        scan: () async => [
          DevEcoEmulator(
            name: 'Test Phone',
            apiVersion: '26',
            deviceType: 'phone',
            state: wasRunning ? 'Running' : 'Stopped',
          ),
        ],
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Test Phone'));
      await tester.pump();
      final action = running
          ? find.widgetWithText(FilledButton, '启动')
          : find.widgetWithText(OutlinedButton, '停止');
      await tester.tap(action);
      await tester.pump();
      expect(service.stateRequests, [(cli, 'Test Phone', running)]);
      expect(tester.widget<ButtonStyleButton>(action).onPressed, isNull);
      wasRunning = running;
      service.stateResult.complete(true);
      await tester.pumpAndSettle();
      expect(find.text(running ? '已运行' : '已停止'), findsOneWidget);
      expect(service.detectionCount, 0);
    });
  }

  testWidgets('CLI 读取失败时可重试并跳过 IDE 安装提示', (tester) async {
    final service = _StudioService(detect: () async => null);
    var failed = true;
    await _pumpView(
      tester,
      service: service,
      browser: _BrowserLauncher(),
      cliPath: '/tools/Emulator',
      scan: () async {
        if (failed) throw const FormatException();
        return [];
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('读取 HarmonyOS 模拟器列表失败'), findsOneWidget);
    failed = false;
    await tester.tap(find.widgetWithText(FilledButton, '重试'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Emulator -create'), findsOneWidget);
    expect(service.detectionCount, 0);
  });

  testWidgets('其他平台显示通用安装引导', (tester) async {
    final service = _StudioService(
      platform: TargetPlatform.windows,
      detect: () async => null,
    );
    await _pumpView(
      tester,
      service: service,
      browser: _BrowserLauncher(),
      scan: () async => [],
    );
    await tester.pumpAndSettle();
    expect(service.detectionCount, 0);
    expect(find.text('未发现本地 HarmonyOS 模拟器'), findsOneWidget);
    expect(
      find.widgetWithText(FilledButton, '下载 DevEco Studio'),
      findsOneWidget,
    );
  });

  testWidgets('DevEco 英文列表本地化选中项操作和 Studio 提示', (tester) async {
    final service = _StudioService(detect: () async => null);
    await _pumpView(
      tester,
      service: service,
      browser: _BrowserLauncher(),
      language: 'en',
      viewport: const Size(1200, 700),
      scan: () async => [
        const DevEcoEmulator(
          name: 'MyPhone',
          apiVersion: 'API 12',
          deviceType: 'Phone',
          state: 'Stopped',
          configPath: '/emulators/MyPhone',
        ),
        const DevEcoEmulator(
          name: 'MyTablet',
          apiVersion: 'API 12',
          deviceType: 'Tablet',
          state: 'Running',
        ),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.text('Running'), findsOneWidget);
    expect(find.byTooltip('Open configuration folder'), findsOneWidget);
    await tester.tap(find.text('MyPhone'));
    await tester.pumpAndSettle();
    expect(find.text('Config Folder'), findsOneWidget);
    await tester.tap(find.text('Start'));
    await tester.pump();
    // 无 CLI 时，启动和停止都交给 DevEco Studio。
    expect(service.openedPaths, [null]);

    await tester.tap(find.text('MyTablet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stop'));
    await tester.pump();
    expect(service.openedPaths, [null, null]);
    await tester.tap(find.byTooltip('Open DevEco Studio'));
    expect(service.openedPaths, [null, null, null]);
    service.openResult.complete(false);
    await tester.pumpAndSettle();
    expect(
      find.text('Could not open DevEco Studio. Check that it is installed.'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('有本地模拟器及搜索无匹配时跳过应用探测', (tester) async {
    final service = _StudioService(detect: () async => null);
    await _pumpView(
      tester,
      service: service,
      browser: _BrowserLauncher(),
      viewport: const Size(620, 700),
      scan: () async => [
        const DevEcoEmulator(
          name: 'Test Phone',
          apiVersion: 'API 12',
          deviceType: 'Phone',
          state: 'Stopped',
        ),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.text('Test Phone'), findsOneWidget);
    final search = find.byType(TextField);
    await tester.enterText(search, 'no matches');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配 "no matches" 的模拟器'), findsOneWidget);
    expect(search, findsOneWidget);
    expect(service.detectionCount, 0);
  });
}
