import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../core/scrcpy/screen_record_provider.dart';
import '../model/screenshot_state.dart';

/// 将本页发起的设备录屏映射为截图工具栏的五个阶段。文件收尾和通知属于窗口。
class ScreenshotRecordRunner {
  ScreenshotRecordRunner({
    required this.deviceId,
    required this.ref,
    required this.onPhaseChanged,
    required this.onDurationChanged,
  });

  final String deviceId;
  final Ref ref;
  final ValueChanged<ScreenRecordPhase> onPhaseChanged;
  final ValueChanged<int> onDurationChanged;

  ScreenRecordNotifier? _session;
  ProviderSubscription<ScreenRecordState>? _subscription;
  bool _disposed = false;

  Future<void> startRecording({required BuildContext context}) async {
    if (_disposed || _session != null) return;
    final provider = screenRecordProvider(deviceId);
    if (ref.read(provider).isActive) {
      _showMessage(context, context.l10n.t('deviceRecordingAlreadyActive'));
      return;
    }

    final session = ref.read(provider.notifier);
    _session = session;
    _subscription = ref.listen(provider, (previous, next) {
      if (_disposed) return;
      final phase = _phase(next);
      if (previous == null || phase != _phase(previous)) onPhaseChanged(phase);
      if (next.isStarting ||
          previous?.durationSeconds != next.durationSeconds) {
        onDurationChanged(next.durationSeconds);
      }
      if (!next.isActive) {
        _release();
        if (next.error case final error?) _showError(context, error);
      }
    });
    try {
      await session.start();
    } catch (error) {
      if (context.mounted) _showError(context, error);
    }
  }

  Future<void> stopRecording({required BuildContext context}) async {
    if (_disposed) return;
    try {
      await _session?.stop();
    } catch (error) {
      if (context.mounted) _showError(context, error);
    }
  }

  /// 页面离开时只结束自己发起的录屏。已启动的会话继续完成本地写盘并通知窗口。
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final session = _session;
    _release();
    if (session != null && !session.cancelStarting()) {
      // 在当前页面的销毁流程之后收尾，避免在 Widget 卸载期间通知其他控件。
      scheduleMicrotask(() => session.stop().ignore());
    }
  }

  void _release() {
    _subscription?.close();
    _subscription = null;
    _session = null;
  }

  ScreenRecordPhase _phase(ScreenRecordState state) {
    if (state.isStarting) return ScreenRecordPhase.starting;
    if (state.isSaving) return ScreenRecordPhase.saving;
    if (state.isStopping) return ScreenRecordPhase.stopping;
    if (state.isRecording) return ScreenRecordPhase.recording;
    return ScreenRecordPhase.idle;
  }

  void _showError(BuildContext context, Object error) {
    if (_disposed || !context.mounted) return;
    _showMessage(
      context,
      context.l10n.t('recordFailed').replaceAll('{error}', '$error'),
    );
  }

  void _showMessage(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}
