import 'dart:convert';
import 'dart:developer' as developer;

import 'package:shared_preferences/shared_preferences.dart';

import 'service_diagnostic.dart';

/// 主窗口只保留最近一次诊断摘要。路径、地址、设备名和错误正文不写入偏好。
class ServiceDiagnosticsStore {
  ServiceDiagnosticsStore(this._preferences);

  static const preferencesKey = 'serviceDiagnostics.snapshot.v1';
  final SharedPreferences _preferences;
  Future<void> _writing = Future.value();

  /// 按稳定名称恢复，新增的服务等待本次检查。缓存损坏时直接重新检查。
  ServiceDiagnosticsState? load() {
    try {
      final raw = _preferences.getString(preferencesKey);
      if (raw == null) return null;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final checkedAt = DateTime.fromMicrosecondsSinceEpoch(
        data['checkedAt'] as int,
      );
      final saved = data['services'] as Map<String, dynamic>;
      final entries = <ServiceDiagnostic>[];
      for (final service in DiagnosticService.values) {
        final item = saved[service.name];
        if (item == null) {
          entries.add(ServiceDiagnostic(service: service));
          continue;
        }
        final status = ServiceDiagnosticStatus.values.byName(
          item['status'] as String,
        );
        entries.add(
          ServiceDiagnostic(
            service: service,
            status: status,
            reasonKey: item['reason'] as String,
            adviceKey: item['advice'] as String,
          ),
        );
      }
      return ServiceDiagnosticsState(
        entries: List.unmodifiable(entries),
        checkedAt: checkedAt,
      );
    } catch (error) {
      _report(error);
      return null;
    }
  }

  /// 只写已完成的快照，串行提交，防止较慢的旧写入覆盖后一次手动复查。
  Future<void> save(ServiceDiagnosticsState snapshot) {
    final checkedAt = snapshot.checkedAt;
    if (snapshot.isChecking || checkedAt == null) return _writing;
    return _writing = _writing.then((_) async {
      try {
        final raw = jsonEncode({
          'checkedAt': checkedAt.microsecondsSinceEpoch,
          'services': {
            for (final entry in snapshot.entries)
              if (entry.status != ServiceDiagnosticStatus.notChecked &&
                  entry.status != ServiceDiagnosticStatus.checking)
                entry.service.name: {
                  'status': entry.status.name,
                  'reason': entry.reasonKey,
                  'advice': entry.adviceKey,
                },
          },
        });
        if (!await _preferences.setString(preferencesKey, raw)) {
          throw StateError('Failed to save service diagnostics');
        }
      } catch (error) {
        _report(error);
      }
    });
  }

  /// 偏好读写失败不影响本轮检查或后续保存。
  static void _report(Object error) {
    developer.log(
      'Service diagnostics storage failed: ${error.runtimeType}',
      name: 'diagnostics',
    );
  }
}
