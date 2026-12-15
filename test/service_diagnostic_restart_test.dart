import 'dart:async';
import 'dart:io';

import 'package:any_deck/app/widget/app_toast.dart';
import 'package:any_deck/core/adb/adb_environment_service.dart';
import 'package:any_deck/core/adb/adb_result.dart';
import 'package:any_deck/core/adb/adb_service.dart';
import 'package:any_deck/core/adb/discovered_device.dart';
import 'package:any_deck/core/diagnostics/service_diagnostic.dart';
import 'package:any_deck/core/diagnostics/service_diagnostics_store.dart';
import 'package:any_deck/core/harmony/hdc_service.dart';
import 'package:any_deck/core/ios/ios_command_service.dart';
import 'package:any_deck/core/ios/ios_device_service.dart';
import 'package:any_deck/core/ios/ios_mirror_service.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/features/diagnostics/controller/service_diagnostic_checks.dart';
import 'package:any_deck/features/diagnostics/controller/service_diagnostics_controller.dart';
import 'package:any_deck/features/diagnostics/widgets/services_diagnostics_panel.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/controlled_process.dart';
import 'support/shortcut_test_fixture.dart';

const _ok = AdbResult(exitCode: 0, stdout: '', stderr: '');
const _failure = AdbResult(
  exitCode: 1,
  stdout: '',
  stderr: 'token=private-value',
);

/// 隔离应用启动时与安装引导共用的版本查询。
class _Environment extends AdbEnvironmentNotifier {
  @override
  Future<AdbEnvironmentInfo> check() async =>
      const AdbEnvironmentInfo(status: AdbEnvironmentStatus.ready);
}

/// 仅替换进程边界，实际执行 ADB 重启、失败短路与 Tracker 逻辑。
class _Adb extends AdbService {
  final calls = <List<String>>[];
  Completer<AdbResult>? pending;
  final process = ControlledProcess();

  @override
  Future<List<DiscoveredDevice>> listDevices() async => [];

  @override
  Future<Process> start(List<String> args) async => process;

  @override
  Future<AdbResult> run(
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    calls.add(args);
    return await pending?.future ?? _ok;
  }
}

/// HDC 旧版本可单独模拟第一次命令不支持或回退停止失败。
class _Hdc extends HdcService {
  final calls = <List<String>>[];
  final results = <AdbResult>[];
  int refreshes = 0;

  @override
  Future<List<DiscoveredDevice>> listDevices() async {
    refreshes++;
    return [];
  }

  @override
  Future<AdbResult> run(
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    calls.add(args);
    return results.isEmpty ? _ok : results.removeAt(0);
  }
}

/// 将定时扫描与显式重启命令分开计数，避免访问真实手机。
class _IosDevices extends IosDeviceService {
  int queries = 0;
  Completer<List<DiscoveredDevice>>? pending;

  @override
  Future<List<DiscoveredDevice>> listDevices() async {
    queries++;
    return await pending?.future ?? [];
  }
}

class _IosCommands extends IosCommandService {
  final calls = <List<String>>[];
  String output = '{"deviceList":[{"Udid":"phone","ConnectionType":"USB"}]}';

  @override
  Future<AdbResult> run(
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    calls.add(args);
    return AdbResult(exitCode: 0, stdout: output, stderr: '');
  }
}

/// 所有版本探针使用内存结果，只有点击对应按钮才走重启路径。
class _Fixture {
  final adb = _Adb();
  final hdc = _Hdc();
  final devices = _IosDevices();
  final ios = _IosCommands();
  final checks = <DiagnosticService>[];
  late final container = ProviderContainer(
    overrides: [
      adbEnvironmentProvider.overrideWith(_Environment.new),
      adbServiceProvider.overrideWithValue(adb),
      adbTrackSessionFactoryProvider.overrideWithValue(() => throw StateError('test ADB unavailable')),
      hdcServiceProvider.overrideWithValue(hdc),
      iosDeviceServiceProvider.overrideWithValue(devices),
      iosCommandServiceProvider.overrideWithValue(ios),
      serviceDiagnosticChecksProvider.overrideWithValue({
        for (final id in DiagnosticService.values)
          id: () async {
            checks.add(id);
            return diagnosticResult(id, ServiceDiagnosticStatus.ready);
          },
      }),
    ],
  );

  ServiceDiagnosticsController get controller =>
      container.read(serviceDiagnosticsProvider.notifier);
  ServiceDiagnosticsState get state =>
      container.read(serviceDiagnosticsProvider);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final (language, width) in [('zh', 500.0), ('en', 295.0)]) {
    testWidgets('三平台重启紧邻安装引导，窄窗换行并且只操作目标服务 $language', (tester) async {
      final f = _Fixture();
      addTearDown(AppToast.dismiss);
      await tester.binding.setSurfaceSize(Size(width, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        shortcutTestApp(
          container: f.container,
          language: language,
          brightness: language == 'zh' ? Brightness.light : Brightness.dark,
          child: ServicesDiagnosticsPanel(onClose: () {}),
        ),
      );
      final guide = find.text(
        language == 'zh'
            ? '打开安装与配置引导'
            : 'Open installation & configuration guide',
      );
      for (final (service, zh, en) in [
        (DiagnosticService.adb, '重启 ADB 服务', 'Restart ADB Server'),
        (DiagnosticService.hdc, '重启 HDC 服务', 'Restart HDC Server'),
        (DiagnosticService.ios, '重启 iOS 服务', 'Restart iOS Service'),
      ]) {
        await tester.tap(
          find.byKey(ValueKey('diagnostic-details-${service.name}')),
        );
        await tester.pumpAndSettle();
        if (service == DiagnosticService.adb) {
          expect(find.textContaining('mDNS'), findsOneWidget);
          expect(find.textContaining('{frames}'), findsNothing);
        }
        final button = find.text(language == 'zh' ? zh : en);
        expect(button, findsOneWidget);
        expect(guide, findsOneWidget);
        if (language == 'zh') {
          expect(
            tester.getCenter(button).dy,
            closeTo(tester.getCenter(guide).dy, 1),
          );
          expect(
            tester.getTopLeft(button).dx,
            greaterThan(tester.getTopRight(guide).dx),
          );
        } else {
          expect(
            tester.getTopLeft(button).dy,
            greaterThan(tester.getBottomLeft(guide).dy),
          );
        }
        expect(f.checks, isEmpty);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(f.checks, [service]);
        expect(f.state.isChecking, isFalse);
        expect(f.state.issueCount, 0);
        expect(find.byKey(const Key('appToast')), findsOneWidget);
        f.checks.clear();
        await tester.pump(const Duration(seconds: 2));
      }
      expect(f.adb.calls, [
        ['kill-server'],
        ['start-server'],
      ]);
      expect(f.hdc.calls, [
        ['kill', '-r'],
      ]);
      expect(f.ios.calls, [
        ['list', '--details'],
      ]);
      await tester.tap(find.byKey(const ValueKey('diagnostic-details-mirror')));
      await tester.pumpAndSettle();
      expect(guide, findsNothing);
      expect(await f.controller.restart(DiagnosticService.mirror), isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      f.container.dispose();
      await tester.pump();
    });
  }

  testWidgets('重启中禁用按钮并显示进度，关闭面板后仍完成复查', (tester) async {
    final f = _Fixture();
    addTearDown(f.container.dispose);
    final pending = f.adb.pending = Completer();
    await tester.pumpWidget(
      shortcutTestApp(
        container: f.container,
        child: ServicesDiagnosticsPanel(onClose: () {}),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('diagnostic-details-adb')));
    await tester.pumpAndSettle();
    final restart = find.byKey(const ValueKey('diagnostic-restart-adb'));
    await tester.tap(restart);
    await tester.pump();
    expect(find.textContaining('正在重启 ADB 服务'), findsOneWidget);
    await tester.tap(restart);
    await tester.pumpWidget(const SizedBox.shrink());
    pending.complete(_ok);
    await tester.pump();
    expect(f.adb.calls, [
      ['kill-server'],
      ['start-server'],
    ]);
    expect(f.checks, [DiagnosticService.adb]);
    expect(f.state.isChecking, isFalse);
    expect(tester.takeException(), isNull);
  });

  test('ADB 失败不再启动，同项重复操作合并，复查可用也不能掩盖失败', () async {
    final f = _Fixture();
    addTearDown(f.container.dispose);
    final pending = f.adb.pending = Completer();
    final task = f.controller.restart(DiagnosticService.adb);
    expect(f.state.isCheckingService(DiagnosticService.adb), isTrue);
    expect(await f.controller.restart(DiagnosticService.adb), isNull);
    final check = f.controller.runSingle(DiagnosticService.adb);
    pending.complete(_failure);
    expect(await task, isFalse);
    await check;
    expect(f.adb.calls, [
      ['kill-server'],
    ]);
    expect(f.checks, [DiagnosticService.adb]);
    expect(f.state.entries.first.reasonKey, 'restartAdbFailed');
    expect(
      f.state.entries.first.details.single.value,
      isNot(contains('private-value')),
    );
    expect(f.state.issueCount, 1);
    expect(f.state.isChecking, isFalse);
  });

  test('HDC 回退停止失败不能误报成功，成功后复查并替换持久化结果', () async {
    SharedPreferences.setMockInitialValues({});
    final store = ServiceDiagnosticsStore(
      await SharedPreferences.getInstance(),
    );
    final f = _Fixture();
    addTearDown(f.container.dispose);
    f.container.read(deviceDiscoveryTrackerProvider);
    await f.controller.runOnStartup(store);
    expect(f.hdc.calls, isEmpty);
    expect(f.ios.calls, isEmpty);
    f.checks.clear();
    f.hdc.results.addAll([_failure, _failure]);
    expect(await f.controller.restart(DiagnosticService.hdc), isFalse);
    expect(f.hdc.calls, [
      ['kill', '-r'],
      ['kill'],
    ]);
    expect(store.load()!.issueCount, 1);
    final before = f.hdc.refreshes;
    f.hdc.calls.clear();
    f.hdc.results.add(_failure);
    expect(await f.controller.restart(DiagnosticService.hdc), isTrue);
    expect(f.hdc.calls, [
      ['kill', '-r'],
      ['kill'],
      ['start'],
    ]);
    expect(f.hdc.refreshes, greaterThan(before));
    expect(f.checks, [DiagnosticService.hdc, DiagnosticService.hdc]);
    expect(store.load()!.issueCount, 0);
    expect(store.load()!.checkedCount, DiagnosticService.values.length);
  });

  test('iOS 重启先等旧查询，校验列表，失败保留设备并恢复单个定时器', () {
    fakeAsync((clock) {
      final f = _Fixture();
      final tracker = f.container.read(deviceDiscoveryTrackerProvider);
      clock.flushMicrotasks();
      final old = f.devices.pending = Completer();
      clock.elapse(const Duration(seconds: 5));
      final outcomes = <bool?>[];
      f.controller.restart(DiagnosticService.ios).then(outcomes.add);
      clock.elapse(const Duration(seconds: 5));
      expect(f.ios.calls, isEmpty);
      old.complete([]);
      clock.flushMicrotasks();
      expect(outcomes, [true]);
      expect(tracker.currentDevices.single.id, 'phone');
      f.ios.output = '{"level":"WARN","msg":"no list"}';
      f.controller.restart(DiagnosticService.ios).then(outcomes.add);
      clock.flushMicrotasks();
      expect(outcomes, [true, false]);
      expect(tracker.currentDevices.single.id, 'phone');
      f.ios.output = '{"deviceList":[]}';
      f.controller.restart(DiagnosticService.ios).then(outcomes.add);
      clock.flushMicrotasks();
      expect(outcomes, [true, false, true]);
      expect(tracker.currentDevices, isEmpty);
      final count = f.devices.queries;
      clock.elapse(const Duration(seconds: 5));
      expect(f.devices.queries, count + 1);
      expect(f.adb.process.signals, isEmpty);
      f.container.dispose();
      clock.flushMicrotasks();
      expect(clock.periodicTimerCount, 0);
    });
  });
}
