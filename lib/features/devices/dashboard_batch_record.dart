part of '../dashboard_screen.dart';

/// 复用现有录屏会话执行批量录屏，独立维护录屏弹窗状态。
class _BatchRecordDialog extends ConsumerStatefulWidget {
  final List<RegisteredDevice> devices;

  const _BatchRecordDialog({required this.devices});

  @override
  ConsumerState<_BatchRecordDialog> createState() => _BatchRecordDialogState();
}

class _BatchRecordDialogState extends ConsumerState<_BatchRecordDialog> {
  final _sessions = <String, ScreenRecordNotifier>{};
  final _states = <String, ScreenRecordState>{};
  final _errors = <String, String>{};
  bool _launching = true;
  bool _stopping = false;
  int _duration = 0;
  Timer? _timer;

  bool get _recording => _launching || _sessions.isNotEmpty;

  @override
  void initState() {
    super.initState();
    // 等待弹窗挂载后启动，让设备墙和列表也能订阅同一个录制状态。
    scheduleMicrotask(_startAll);
  }

  @override
  void dispose() {
    _timer?.cancel();
    final owned = _sessions.values.toList();
    _sessions.clear();
    // 关闭弹窗仍由设备会话完成转存，文件通知独立于弹窗的生命周期。
    scheduleMicrotask(() {
      for (final session in owned) {
        if (!session.cancelStarting()) session.stop().ignore();
      }
    });
    super.dispose();
  }

  Future<void> _startAll() async {
    if (!mounted) return;
    var hasDeviceTimeLimit = false;
    for (final device in widget.devices) {
      if (!mounted || _stopping) break;
      final id = device.id;
      final provider = screenRecordProvider(id);
      if (ref.read(provider).isActive) {
        _errors[id] = context.l10n.t('deviceRecordingAlreadyActive');
        continue;
      }
      final session = ref.read(provider.notifier);
      _sessions[id] = session;
      // 单台设备可以提前结束。只跟踪本批次发起的会话，随后即释放所有权。
      ref.listenManual(provider, (previous, next) {
        if (!_sessions.containsKey(id) ||
            (previous?.isCapturing == true && next.isCapturing)) {
          return;
        }
        setState(() {
          _states[id] = next;
          if (!next.isActive) _sessions.remove(id);
          if (next.error case final error?) _errors[id] = error;
        });
        if (!_recording) _timer?.cancel();
      });
      try {
        await session.start();
        hasDeviceTimeLimit |= session.hasDeviceTimeLimit;
      } catch (error) {
        if (mounted) setState(() => _errors[id] = error.toString());
      }
    }

    if (!mounted) return;
    setState(() => _launching = false);
    if (!_recording || _stopping) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() => _duration = timer.tick);
      if (hasDeviceTimeLimit && _duration >= 180) unawaited(_stopAll());
    });
  }

  Future<void> _stopAll() async {
    if (_stopping) return;
    _timer?.cancel();
    setState(() => _stopping = true);
    // 各设备独立收尾，成功文件可立即打开，无需等待同批的其他设备。
    await Future.wait(_sessions.entries.toList().map((entry) async {
      if (entry.value.cancelStarting()) return;
      try {
        await entry.value.stop();
      } catch (error) {
        if (mounted) setState(() => _errors[entry.key] = error.toString());
      }
    }));
  }

  String _status(String id) {
    final l10n = context.l10n;
    final state = _states[id];
    if (_errors[id] case final error?) {
      return l10n.t('recordFailed').replaceAll('{error}', error);
    }
    if (state?.savedPath case final path?) {
      return l10n.t('recordSuccess').replaceAll('{path}', path);
    }
    if (state?.isStarting == true) return l10n.t('deviceRecordingStarting');
    if (state?.isStopping == true) return l10n.t('deviceRecordingSaving');
    if (state?.isRecording == true) return l10n.t('batchRecordingActive');
    return l10n.t(_stopping ? 'batchRecordingNotStarted' : 'batchRecordingWaiting');
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('批量屏幕录制'),
      content: SizedBox(
        width: 500,
        height: 350,
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (_recording) ...[
                  const _PulsingRecordDot(),
                  const SizedBox(width: 8),
                ],
                Text(
                  _recording ? '正在录屏: ${_formatDuration(_duration)}' : '录屏已结束',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: _recording ? Colors.red : Colors.grey,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: ListView.separated(
                itemCount: widget.devices.length,
                separatorBuilder: (context, index) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final device = widget.devices[index];
                  final status = _status(device.id);
                  final isErr = _errors.containsKey(device.id);

                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          device.displayName,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          status,
                          style: TextStyle(
                            fontSize: 12,
                            color: isErr ? Colors.red : Colors.grey[700],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        if (_recording)
          FilledButton.icon(
            onPressed: _stopping ? null : _stopAll,
            icon: const Icon(CupertinoIcons.stop),
            label: Text(_stopping ? '正在停止...' : '停止录屏并保存'),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
          )
        else
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.l10n.t('close')),
          ),
      ],
    );
  }
}

// ==========================================
// 批量计划任务及管理器
// ==========================================
