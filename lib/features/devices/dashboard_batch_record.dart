part of '../dashboard_screen.dart';

/// 复用现有录屏会话执行批量录屏，独立维护录屏弹窗状态。
class _BatchRecordDialog extends ConsumerStatefulWidget {
  final List<RegisteredDevice> devices;

  const _BatchRecordDialog({required this.devices});

  @override
  ConsumerState<_BatchRecordDialog> createState() => _BatchRecordDialogState();
}

class _BatchRecordDialogState extends ConsumerState<_BatchRecordDialog> {
  final Map<String, Process> _processes = {};
  final Map<String, HostRecordingBackend> _hostRecordings = {};
  final Set<String> _failedHostRecordings = {};
  Future<void>? _starting;
  bool _recording = false;
  int _duration = 0;
  Timer? _timer;
  bool _stopping = false;
  final Map<String, String> _statuses = {};
  final Map<String, bool> _isHostRecordingMap = {};
  final Map<String, String> _localRecordPaths = {};

  @override
  void initState() {
    super.initState();
    _starting = _startAll();
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (_recording) {
      // 电脑录屏后端负责收尾并发布 MP4，关闭弹窗只释放仍在运行的会话。
      for (final host in _hostRecordings.values) {
        host.cancel();
        unawaited(host.stop().catchError((Object _) {}));
      }
      // Emergency clean up of remaining recording processes
      for (final device in widget.devices) {
        if (_processes.containsKey(device.id) && _isHostRecordingMap[device.id] != true) {
          ref.read(adbServiceProvider).stopScreenRecord(
            device.id, remotePath: '/sdcard/adb_batch_record_temp.mp4',
          );
        }
      }
      for (final p in _processes.values) {
        p.kill();
      }
    }
    super.dispose();
  }

  Future<void> _startAll() async {
    setState(() {
      _recording = true;
      _duration = 0;
    });

    final settings = ref.read(appSettingsProvider);
    final hostPlatform = ref.read(hostPlatformServiceProvider);

    for (final device in widget.devices) {
      if (!mounted || _stopping) break;
      try {
        // Check if device supports screenrecord
        final isSupported = await ref
            .read(adbServiceProvider)
            .isScreenRecordSupported(device.id);

        if (!mounted || _stopping) break;
        final useHostRecord = settings.forceHostRecording || !isSupported;
        _isHostRecordingMap[device.id] = useHostRecord;

        // 两种录屏后端共用本批次的设置，电脑录屏直接在目标卷收尾。
        final localPath = hostPlatform.generateRecordPath(
          settings.screenshotSavePath,
          device.id,
        );
        await File(localPath).parent.create(recursive: true);
        if (!mounted || _stopping) return;
        _localRecordPaths[device.id] = localPath;

        if (useHostRecord) {
          final host = ref.read(hostRecordingFactoryProvider)(device.id, localPath);
          _hostRecordings[device.id] = host;
          await host.start();
          if (!mounted) { await host.stop(); return; }
          host.exited.then((error) {
            if (!mounted || _stopping || error == null) return;
            setState(() {
              _failedHostRecordings.add(device.id);
              _statuses[device.id] = context.l10n.t('recordFailed').replaceAll('{error}', error);
            });
            unawaited(host.stop().catchError((Object _) {}));
          });
        } else {
          // Pre-clean up any leftover temporary recording file
          try {
            await ref
                .read(fileManagerServiceProvider)
                .delete(device.id, '/sdcard/adb_batch_record_temp.mp4');
          } catch (_) {}

          final process = await ref
              .read(adbServiceProvider)
              .startScreenRecord(device.id, '/sdcard/adb_batch_record_temp.mp4');
          _processes[device.id] = process;
        }
        _statuses[device.id] = '正在录制...';
      } catch (e) {
        _failedHostRecordings.add(device.id);
        _statuses[device.id] = '录制启动失败: $e';
      }
    }

    if (!mounted || _stopping) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() {
        _duration++;
      });
      if (_processes.isNotEmpty && _duration >= 180) {
        // 3-minute limit
        _stopAll();
      }
    });
  }

  Future<void> _stopAll() async {
    if (_stopping) return;
    _timer?.cancel();
    setState(() {
      _stopping = true;
    });

    for (final host in _hostRecordings.values) { host.cancel(); }
    await _starting;
    // 各设备独立收尾，避免单个失败设备将批量等待时间放大。
    await Future.wait(_hostRecordings.entries.map((entry) async {
      try {
        await entry.value.stop();
      } catch (error) {
        _failedHostRecordings.add(entry.key);
        if (mounted) {
          _statuses[entry.key] = context.l10n.t('recordFailed').replaceAll('{error}', '$error');
        }
      }
    }));
    if (!mounted) return;

    // 1. Send SIGINT (kill -2) to all devices to properly finish recording (if not host-recording)
    for (final device in widget.devices) {
      if (_processes.containsKey(device.id) && _isHostRecordingMap[device.id] != true) {
        await ref.read(adbServiceProvider).stopScreenRecord(
          device.id, remotePath: '/sdcard/adb_batch_record_temp.mp4',
        );
      }
    }

    // 2. Wait for host process wrapper exits
    for (final entry in _processes.entries) {
      try {
        if (_isHostRecordingMap[entry.key] == true) {
          entry.value.kill();
          await entry.value.exitCode;
        } else {
          await entry.value.exitCode.timeout(
            const Duration(seconds: 5),
            onTimeout: () {
              entry.value.kill();
              return 0;
            },
          );
        }
      } catch (_) {}
    }

    // Let filesystem sync
    await Future.delayed(const Duration(milliseconds: 500));

    if (!mounted) return;

    final files = ref.read(fileManagerServiceProvider);
    final saved = context.l10n.t('recordSuccess');
    for (final device in widget.devices) {
      if (!mounted) return;
      final localPath = _localRecordPaths[device.id];
      if (localPath == null || _failedHostRecordings.contains(device.id)) {
        continue;
      }

      setState(() {
        _statuses[device.id] = '正在保存视频文件...';
      });
      try {
        if (_isHostRecordingMap[device.id] == true) {
          if (!await File(localPath).exists()) {
            _statuses[device.id] = '本地视频文件丢失';
            continue;
          }
        } else {
          const remotePath = '/sdcard/adb_batch_record_temp.mp4';
          final result = await files.pull(device.id, remotePath, localPath);
          try {
            await files.delete(device.id, remotePath);
          } catch (_) {}
          if (!result.isSuccess) {
            _statuses[device.id] = '下载失败: ${result.stderr}';
            continue;
          }
        }
        _statuses[device.id] = saved.replaceAll('{path}', localPath);
      } catch (e) {
        _statuses[device.id] = '出错: $e';
      }
    }

    if (!mounted) return;
    setState(() {
      _recording = false;
      _stopping = false;
    });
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
                  final status = _statuses[device.id] ?? '等待录制...';
                  final isErr = status.contains('失败') || status.contains('出错');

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
