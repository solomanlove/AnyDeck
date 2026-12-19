import 'dart:async';
import 'dart:io';

import 'package:any_deck/app/settings/app_settings.dart';
import 'package:any_deck/app/settings/app_settings_controller.dart';
import 'package:any_deck/core/adb/adb_environment_service.dart';
import 'package:any_deck/core/diagnostics/service_diagnostic.dart';
import 'package:any_deck/core/diagnostics/service_diagnostics_store.dart';
import 'package:any_deck/features/diagnostics/controller/service_diagnostic_checks.dart';
import 'package:any_deck/features/diagnostics/controller/service_diagnostics_controller.dart';
import 'package:any_deck/features/diagnostics/widgets/services_diagnostics_panel.dart';
import 'package:any_deck/features/mcp/controller/mcp_server_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'support/shortcut_test_fixture.dart' show shortcutTestApp;

/// 保留安装引导的真实调用链，替换实际的 adb --version。
class _Adb extends AdbEnvironmentNotifier {
  _Adb(this.calls);
  final List<DiagnosticService> calls;

  @override
  Future<AdbEnvironmentInfo> check() async {
    calls.add(DiagnosticService.adb);
    return const AdbEnvironmentInfo(
      status: AdbEnvironmentStatus.ready,
      adbPath: '/private/tool/adb',
    );
  }
}

/// 先报告缺失，再模拟一键安装成功。
class _NewAdb extends AdbEnvironmentNotifier {
  @override
  Future<AdbEnvironmentInfo> check() async {
    return state = const AdbEnvironmentInfo(status: AdbEnvironmentStatus.missing);
  }

  void installed() {
    state = const AdbEnvironmentInfo(status: AdbEnvironmentStatus.ready);
  }
}

/// 模拟首次加载后用户关闭了两类通知。
class _Settings extends AppSettingsController {
  final loaded = Completer<void>();

  @override
  AppSettings build() => const AppSettings();

  @override
  Future<void> get settingsLoaded => loaded.future;

  void finish() {
    state = const AppSettings(
      deviceConnectNotification: false,
      harmonyShareNotifications: false,
    );
    loaded.complete();
  }
}

/// 模拟一次写入错误，再验证后续手动检查能够恢复保存。
class _FailOnce extends InMemorySharedPreferencesStore {
  _FailOnce()
    : super.withData({
        'flutter.${ServiceDiagnosticsStore.preferencesKey}': '{broken',
      });
  int writes = 0;

  @override
  Future<bool> setValue(String type, String key, Object value) async {
    if (++writes == 1) throw StateError('write failed');
    return super.setValue(type, key, value);
  }
}

/// 挂起首次写入，验证用户手动复查不必等待上次保存，旧快照也不会反覆盖。
class _DelayedWrite extends InMemorySharedPreferencesStore {
  _DelayedWrite() : super.empty();
  final started = Completer<void>();
  final release = Completer<void>();

  @override
  Future<bool> setValue(String type, String key, Object value) async {
    if (!started.isCompleted) {
      started.complete();
      await release.future;
    }
    return super.setValue(type, key, value);
  }
}

/// 实际运行控制器、超时与持久化逻辑，其余探针不访问宿主服务。
ProviderContainer _container(
  List<DiagnosticService> calls, {
  Future<void>? waitForHdc,
  bool missingHdc = false,
  AdbEnvironmentNotifier? adb,
}) {
  final checks = <DiagnosticService, DiagnosticCheck>{
    for (final id in DiagnosticService.values)
      id: () async {
        calls.add(id);
        if (id == DiagnosticService.hdc) await waitForHdc;
        return diagnosticResult(
          id,
          id == DiagnosticService.hdc && missingHdc
              ? ServiceDiagnosticStatus.missing
              : ServiceDiagnosticStatus.ready,
          details: const [
            DiagnosticDetail('diagnosticsEndpoint', '192.168.1.2:1234'),
            DiagnosticDetail('diagnosticsTechnicalError', 'private message'),
          ],
        );
      },
  };
  final container = ProviderContainer(
    overrides: [
      adbEnvironmentProvider.overrideWith(() => adb ?? _Adb(calls)),
      serviceDiagnosticChecksProvider.overrideWithValue(checks),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('重新检测 ADB 就绪后更新缺失计数并保留其他服务结果', () async {
    final adb = _NewAdb();
    final calls = <DiagnosticService>[];
    final container = _container(calls, missingHdc: true, adb: adb);
    final store = ServiceDiagnosticsStore(await SharedPreferences.getInstance());
    await container.read(serviceDiagnosticsProvider.notifier).runOnStartup(store);
    expect(container.read(serviceDiagnosticsProvider).issueCount, 2);
    adb.installed();
    await Future<void>.delayed(Duration.zero);
    expect(container.read(serviceDiagnosticsProvider).issueCount, 1);
    expect(store.load()!.issueCount, 1);
    expect(calls, isNot(contains(DiagnosticService.adb)));
  });

  testWidgets('启动和安装引导只检查一次，重启展示旧结果，完成后替换', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final store = ServiceDiagnosticsStore(prefs);
    final calls = <DiagnosticService>[];
    final first = _container(calls, missingHdc: true);
    final controller = first.read(serviceDiagnosticsProvider.notifier);
    final task = controller.runOnStartup(store);
    expect(controller.runOnStartup(store), same(task));
    expect(controller.run(), same(task));
    expect(controller.runSingle(DiagnosticService.hdc), same(task));
    await task;
    await controller.runOnStartup(store);
    expect(calls, unorderedEquals(DiagnosticService.values));
    final result = first.read(serviceDiagnosticsProvider);
    expect(result.checkedCount, DiagnosticService.values.length);
    expect(result.issueCount, 1);
    expect(result.entries.first.details.single.value, '/private/tool/adb');
    await prefs.reload();
    final raw = prefs.getString(ServiceDiagnosticsStore.preferencesKey)!;
    for (final value in ['/private/tool', '192.168.1.2', 'private message']) {
      expect(raw, isNot(contains(value)));
    }

    // 新容器模拟再次启动，HDC 探针暂未完成，面板需要标明上次结果。
    final pending = Completer<void>();
    final nextCalls = <DiagnosticService>[];
    final next = _container(nextCalls, waitForHdc: pending.future);
    final nextController = next.read(serviceDiagnosticsProvider.notifier);
    final refresh = nextController.runOnStartup(ServiceDiagnosticsStore(prefs));
    final cached = next.read(serviceDiagnosticsProvider);
    expect(cached.isChecking, isTrue);
    expect(cached.checkedAt, result.checkedAt);
    expect(cached.issueCount, 1);
    expect(cached.entries.first.details, isEmpty);
    expect(cached.entries.first.reasonKey, 'diagnosticsToolReady');
    expect(cached.entries.first.adviceKey, 'diagnosticsReadyAdvice');
    await tester.pumpWidget(
      shortcutTestApp(
        container: next,
        child: ServicesDiagnosticsPanel(onClose: () {}),
      ),
    );
    final panel = find.byType(ServicesDiagnosticsPanel);
    await next
        .read(adbEnvironmentProvider.notifier)
        .checkAndPromptIfNeeded(tester.element(panel));
    expect(find.text('正在刷新，列表显示上次检查结果'), findsOneWidget);
    expect(find.text('依赖缺失'), findsOneWidget);
    expect(prefs.getString(ServiceDiagnosticsStore.preferencesKey), raw);
    pending.complete();
    await refresh;
    await tester.pumpAndSettle();
    expect(nextCalls, unorderedEquals(DiagnosticService.values));
    expect(find.text('未发现问题'), findsOneWidget);
    expect(find.text('依赖缺失'), findsNothing);
    await prefs.reload();
    expect(store.load()!.issueCount, 0);
    expect(
      store.load()!.checkedAt,
      next.read(serviceDiagnosticsProvider).checkedAt,
    );
  });

  test('并发单项复查不保存检查中占位，手动全量仍会重新检查并保存', () async {
    final prefs = await SharedPreferences.getInstance();
    final store = ServiceDiagnosticsStore(prefs);
    final calls = <DiagnosticService>[];
    final container = _container(calls);
    final controller = container.read(serviceDiagnosticsProvider.notifier);
    await controller.runOnStartup(store);
    calls.clear();
    final checks = container.read(serviceDiagnosticChecksProvider);
    final pending = Completer<ServiceDiagnostic>();
    checks[DiagnosticService.hdc] = () => pending.future;
    checks[DiagnosticService.ios] = () async => diagnosticResult(
      DiagnosticService.ios,
      ServiceDiagnosticStatus.missing,
    );
    final hdc = controller.runSingle(DiagnosticService.hdc);
    await controller.runSingle(DiagnosticService.ios);
    expect(store.load()!.checkedCount, DiagnosticService.values.length);
    pending.complete(
      diagnosticResult(DiagnosticService.hdc, ServiceDiagnosticStatus.error),
    );
    await hdc;
    await prefs.reload();
    expect(store.load()!.issueCount, 2);
    expect(store.load()!.checkedCount, DiagnosticService.values.length);
    await controller.run();
    expect(calls, contains(DiagnosticService.adb));
    expect(store.load()!.entries.first.reasonKey, 'diagnosticsReadyReason');
  });

  test('启动快照写入较慢时，最后保存的仍是手动复查结果', () async {
    final platform = _DelayedWrite();
    SharedPreferencesStorePlatform.instance = platform;
    final prefs = await SharedPreferences.getInstance();
    final store = ServiceDiagnosticsStore(prefs);
    final container = _container([]);
    final controller = container.read(serviceDiagnosticsProvider.notifier);
    final startup = controller.runOnStartup(store);
    await platform.started.future;
    final checks = container.read(serviceDiagnosticChecksProvider);
    checks[DiagnosticService.hdc] = () async => diagnosticResult(
      DiagnosticService.hdc,
      ServiceDiagnosticStatus.missing,
    );
    final manual = controller.runSingle(DiagnosticService.hdc);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(serviceDiagnosticsProvider).issueCount, 1);
    platform.release.complete();
    await Future.wait([startup, manual]);
    await prefs.reload();
    expect(store.load()!.issueCount, 1);
  });

  test('缓存损坏或保存失败不阻塞诊断，下一次复查可恢复写入', () async {
    final platform = _FailOnce();
    SharedPreferencesStorePlatform.instance = platform;
    final prefs = await SharedPreferences.getInstance();
    final store = ServiceDiagnosticsStore(prefs);
    expect(store.load(), isNull);
    final container = _container([]);
    final controller = container.read(serviceDiagnosticsProvider.notifier);
    await controller.runOnStartup(store);
    expect(
      container.read(serviceDiagnosticsProvider).checkedCount,
      DiagnosticService.values.length,
    );
    await prefs.reload();
    expect(store.load(), isNull);
    await controller.runSingle(DiagnosticService.adb);
    await prefs.reload();
    expect(store.load()!.checkedCount, DiagnosticService.values.length);
  });

  test('MCP 初始化失败不会被启动诊断误判为未启用', () async {
    SharedPreferences.setMockInitialValues({
      'anydeck_mcp_config_v1': '{broken',
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(mcpServerProvider);
    final checks = container.read(serviceDiagnosticChecksProvider);
    final result = await checks[DiagnosticService.mcp]!();
    expect(result.status, ServiceDiagnosticStatus.error);
  });

  test('通知诊断等待用户偏好加载后再决定是否需要读取系统授权', () async {
    final settings = _Settings();
    final container = ProviderContainer(
      overrides: [appSettingsProvider.overrideWith(() => settings)],
    );
    addTearDown(container.dispose);
    final checks = container.read(serviceDiagnosticChecksProvider);
    final status = checks[DiagnosticService.notifications]!();
    settings.finish();
    expect((await status).status, ServiceDiagnosticStatus.disabled);
  }, skip: !Platform.isMacOS);
}
