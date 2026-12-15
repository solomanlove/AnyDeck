import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../app/settings/app_settings_controller.dart';
import '../../../core/adb/adb_environment_service.dart';
import '../../../core/environment/connection_environment_service.dart';
import '../../../core/providers/app_providers.dart';
import '../model/quick_start_state.dart';

/// 仅主窗口注入启动时的偏好快照，子窗口不会读取历史或订阅设备。
final quickStartProvider =
    NotifierProvider<QuickStartController, QuickStartState>(
      () => QuickStartController(null),
    );

/// 在设备发现写入本次连接之前判断历史，未授权设备即使进入历史也可继续引导。
class QuickStartController extends Notifier<QuickStartState> {
  QuickStartController(this._prefs) : _pending = _shouldStart(_prefs);

  static const _key = 'devices.quickStart.v1';
  final SharedPreferences? _prefs;
  final bool _pending;

  static bool _shouldStart(SharedPreferences? prefs) {
    if (prefs == null) return false;
    final stage = prefs.getString(_key);
    if (stage != null) return stage == 'pending';
    return (prefs.getStringList('devices.history') ?? []).isEmpty;
  }

  @override
  QuickStartState build() {
    if (!_pending || ref.read(windowIdProvider).isNotEmpty) {
      return const QuickStartState();
    }
    final initial = ref
        .read(deviceRegistryProvider)
        .where((d) => d.isOnline)
        .firstOrNull;
    if (_prefs!.getString(_key) == null && initial == null) _save('pending');
    // 设备顺序可能变化，推荐始终只跟踪首次上线的目标，断开后不再复现。
    ref.listen(deviceRegistryProvider, (_, devices) {
      if (state.pending) {
        final first = devices.where((d) => d.isOnline).firstOrNull;
        if (first != null) state = _connected(first.id);
      } else if (state.connectedId != null &&
          !devices.any((d) => d.id == state.connectedId && d.isOnline)) {
        state = const QuickStartState();
      }
    });
    return initial == null
        ? const QuickStartState(pending: true)
        : _connected(initial.id);
  }

  /// 首次选择按需探测；ADB 直接共享启动诊断和安装进度，不重复执行命令。
  Future<void> checkTool(
    TargetPlatformType platform, {
    bool refresh = false,
  }) async {
    final info = ref.read(quickStartToolProvider(platform));
    if (info.isBusy ||
        (!refresh && info.status != PlatformToolStatus.unknown)) {
      return;
    }
    if (platform == TargetPlatformType.android) {
      final adb = ref.read(adbEnvironmentProvider.notifier);
      await (refresh ? adb.check() : adb.startupCheck);
    } else {
      await ref
          .read(connectionEnvironmentProvider.notifier)
          .checkPlatform(platform);
    }
  }

  QuickStartState _connected(String id) {
    // 立即记为完成，推荐只存在于本次会话，不持久化设备标识。
    _save('completed');
    return QuickStartState(connectedId: id);
  }

  void dismiss() {
    _save('dismissed');
    state = const QuickStartState();
  }

  void _save(String stage) {
    unawaited(_persist(stage));
  }

  Future<void> _persist(String stage) async {
    try {
      if (!await _prefs!.setString(_key, stage)) {
        debugPrint('快速上手状态保存失败');
      }
    } catch (error) {
      debugPrint('快速上手状态保存失败：$error');
    }
  }
}

/// 将 Android 安装过程和另两个平台的工具检查统一为教程需要的状态。
final quickStartToolProvider =
    Provider.family<PlatformEnvironmentInfo, TargetPlatformType>((
      ref,
      platform,
    ) {
      if (platform != TargetPlatformType.android) {
        return ref.watch(
          connectionEnvironmentProvider.select((value) => value[platform]!),
        );
      }
      final adb = ref.watch(adbEnvironmentProvider);
      return ConnectionEnvironmentService.androidEnvironment(adb).copyWith(
        status: switch (adb.status) {
          AdbEnvironmentStatus.unknown => PlatformToolStatus.unknown,
          AdbEnvironmentStatus.checking => PlatformToolStatus.checking,
          AdbEnvironmentStatus.downloading => PlatformToolStatus.downloading,
          AdbEnvironmentStatus.extracting => PlatformToolStatus.extracting,
          AdbEnvironmentStatus.failed => PlatformToolStatus.failed,
          AdbEnvironmentStatus.ready => PlatformToolStatus.ready,
          AdbEnvironmentStatus.missing => PlatformToolStatus.missing,
        },
        downloadProgress: adb.downloadProgress,
      );
    });
