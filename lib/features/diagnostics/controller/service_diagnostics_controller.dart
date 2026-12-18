import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/adb/adb_environment_service.dart';
import '../../../core/diagnostics/service_diagnostic.dart';
import '../../../core/diagnostics/service_diagnostics_store.dart';
import '../../../core/environment/connection_environment_service.dart';
import 'service_diagnostic_checks.dart';
import 'service_diagnostic_restart.dart';

/// 单项检查可独立替换，测试无需连接手机或启用系统服务。
final serviceDiagnosticChecksProvider =
    Provider<Map<DiagnosticService, DiagnosticCheck>>(
      createServiceDiagnosticChecks,
    );

/// 全局快照在关闭面板后保留；打开面板和读取状态不触发检查。
final serviceDiagnosticsProvider =
    NotifierProvider<ServiceDiagnosticsController, ServiceDiagnosticsState>(
      ServiceDiagnosticsController.new,
    );

/// 检查默认只读。手动重启和复查共用同一个在途任务，避免重复启停。
class ServiceDiagnosticsController extends Notifier<ServiceDiagnosticsState> {
  ServiceDiagnosticsStore? _store;
  Future<void>? _startup;
  Future<void>? _pendingAll;
  final _pendingSingles = <DiagnosticService, Future<ServiceDiagnostic>>{};

  @override
  ServiceDiagnosticsState build() => ServiceDiagnosticsState.initial();

  /// 主窗口启动时恢复上次结果并刷新一次。后续手动复查沿用同一存储。
  Future<void> runOnStartup(ServiceDiagnosticsStore store) {
    final startup = _startup;
    if (startup != null) return startup;
    _store = store;
    // 首次引导安装或重新检测后，复用完成的版本探测，避免重复启动 ADB。
    ref.listen(adbEnvironmentProvider, (_, info) async {
      if (!info.isReady) return;
      await _pendingAll;
      if (!ref.mounted ||
          !identical(ref.read(adbEnvironmentProvider), info) ||
          state.isCheckingService(DiagnosticService.adb) ||
          !state.entries.any(
            (item) =>
                item.service == DiagnosticService.adb &&
                item.status == ServiceDiagnosticStatus.missing,
          )) {
        return;
      }
      final result = diagnosticForPlatformTool(
        DiagnosticService.adb,
        ConnectionEnvironmentService.androidEnvironment(info),
      );
      _publishSingle(result, DateTime.now());
      await store.save(state);
    });
    return _startup = _runAll(startup: true);
  }

  Future<void> run() => _runAll(startup: false);

  /// 全量检查接管在途单项，待所有服务完成后一次性发布完整快照。
  Future<void> _runAll({required bool startup}) {
    final pending = _pendingAll;
    if (pending != null) return pending;
    final cached = startup && state.checkedAt == null ? _store?.load() : null;
    final checks = {
      ...ref.read(serviceDiagnosticChecksProvider),
      if (startup) DiagnosticService.adb: () => checkStartupAdb(ref),
    };
    final task =
        Future.wait([
          for (final service in DiagnosticService.values)
            _pendingSingles[service] ?? _check(service, checks[service]),
        ]).then<void>((entries) async {
          _pendingAll = null;
          if (!ref.mounted) return;
          state = ServiceDiagnosticsState(
            entries: List.unmodifiable(entries),
            checkedAt: DateTime.now(),
          );
          await _store?.save(state);
        });
    _pendingAll = task;
    state = ServiceDiagnosticsState(
      entries:
          cached?.entries ??
          [
            for (final service in DiagnosticService.values)
              ServiceDiagnostic.checking(service),
          ],
      isChecking: true,
      checkedAt: cached?.checkedAt,
    );
    return task;
  }

  /// 只运行指定服务；其他服务的结果与正在执行的检查分别保留。
  Future<void> runSingle(DiagnosticService service) {
    final pending = _pendingAll ?? _pendingSingles[service];
    if (pending != null) return pending;
    return _startSingle(service);
  }

  /// 仅允许用户主动重启连接服务。检查中或重复点击返回 null，不重复提示。
  Future<bool?> restart(DiagnosticService service) async {
    final tool = diagnosticTools[service];
    if (tool == null || state.isCheckingService(service)) return null;
    final result = await _startSingle(service, restart: true);
    return result.status == ServiceDiagnosticStatus.ready;
  }

  Future<ServiceDiagnostic> _startSingle(
    DiagnosticService service, {
    bool restart = false,
  }) {
    final check = ref.read(serviceDiagnosticChecksProvider)[service];
    final operation = restart
        ? _restartAndCheck(service, check)
        : _check(service, check);
    final task = operation.then((result) async {
      _pendingSingles.remove(service);
      if (ref.mounted && _pendingAll == null) {
        _publishSingle(result, DateTime.now());
        await _store?.save(state);
      }
      return result;
    });
    _pendingSingles[service] = task;
    _publishSingle(
      restart
          ? ServiceDiagnostic(
              service: service,
              status: ServiceDiagnosticStatus.checking,
              reasonKey: diagnosticTools[service]!.busyKey,
            )
          : ServiceDiagnostic.checking(service),
      state.checkedAt,
    );
    return task;
  }

  /// 版本命令可用不代表服务重启成功。保留失败信息，并用复查补全路径和版本。
  Future<ServiceDiagnostic> _restartAndCheck(
    DiagnosticService service,
    DiagnosticCheck? check,
  ) async {
    Object? failure;
    try {
      final result = await restartDiagnosticTool(ref, service);
      if (!result.isSuccess) failure = result.message;
    } catch (error) {
      failure = error;
    }
    if (!ref.mounted) return ServiceDiagnostic(service: service);
    final verified = await _check(service, check);
    if (failure == null) return verified;
    return diagnosticResult(
      service,
      verified.status == ServiceDiagnosticStatus.missing
          ? ServiceDiagnosticStatus.missing
          : ServiceDiagnosticStatus.error,
      reason: '${diagnosticTools[service]!.restartKey}Failed',
      advice: 'diagnosticsToolAdvice',
      details: [...verified.details, diagnosticErrorDetail(failure)],
    );
  }

  void _publishSingle(ServiceDiagnostic result, DateTime? checkedAt) {
    state = ServiceDiagnosticsState(
      entries: List.unmodifiable([
        for (final entry in state.entries)
          if (entry.service == result.service) result else entry,
      ]),
      checkingServices: List.unmodifiable(_pendingSingles.keys),
      checkedAt: checkedAt,
    );
  }

  Future<ServiceDiagnostic> _check(
    DiagnosticService service,
    DiagnosticCheck? check,
  ) async {
    if (check == null) {
      return diagnosticResult(
        service,
        ServiceDiagnosticStatus.unknown,
        reason: 'diagnosticsNoStatus',
      );
    }
    try {
      return await check().timeout(const Duration(seconds: 15));
    } on MissingPluginException {
      return diagnosticResult(
        service,
        ServiceDiagnosticStatus.missing,
        reason: 'diagnosticsNativeMissing',
      );
    } on FileSystemException catch (error) {
      return diagnosticResult(
        service,
        ServiceDiagnosticStatus.missing,
        details: [diagnosticErrorDetail(error)],
      );
    } on ProcessException catch (error) {
      return diagnosticResult(
        service,
        error.errorCode == 2
            ? ServiceDiagnosticStatus.missing
            : ServiceDiagnosticStatus.error,
        details: [diagnosticErrorDetail(error)],
      );
    } catch (error) {
      return diagnosticResult(
        service,
        ServiceDiagnosticStatus.error,
        reason: error is TimeoutException ? 'diagnosticsTimeout' : null,
        details: [diagnosticErrorDetail(error)],
      );
    }
  }
}
