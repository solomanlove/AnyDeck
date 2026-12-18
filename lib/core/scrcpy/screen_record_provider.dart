import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/settings/app_settings_controller.dart';
import '../providers/app_providers.dart';
import 'host_media_capabilities.dart';
import 'host_recording_backend.dart';

/// 单台设备的录屏状态，结束后保留本次文件或后台错误供批量进度展示。
class ScreenRecordState {
  const ScreenRecordState({
    required this.isRecording,
    required this.durationSeconds,
    this.isStopping = false,
    this.isStarting = false,
    this.isSaving = false,
    this.savedPath,
    this.error,
  });

  final bool isRecording;
  final int durationSeconds;
  final bool isStopping;
  final bool isStarting;
  final bool isSaving;
  final String? savedPath;
  final String? error;

  bool get isBusy => isStarting || isStopping;
  bool get isActive => isRecording || isBusy;
  bool get isCapturing => isRecording && !isStopping;

  ScreenRecordState copyWith({
    bool? isRecording,
    int? durationSeconds,
    bool? isStopping,
    bool? isSaving,
  }) => ScreenRecordState(
    isRecording: isRecording ?? this.isRecording,
    durationSeconds: durationSeconds ?? this.durationSeconds,
    isStopping: isStopping ?? this.isStopping,
    isStarting: isStarting,
    isSaving: isSaving ?? this.isSaving,
    savedPath: savedPath,
    error: error,
  );
}

/// 独立于设备卡片、菜单和页面的录屏会话，按设备 ID 管理启停与本地保存。
class ScreenRecordNotifier extends Notifier<ScreenRecordState> {
  ScreenRecordNotifier(this.deviceId);

  final String deviceId;
  static const _idle = ScreenRecordState(
    isRecording: false,
    durationSeconds: 0,
  );
  Timer? _timer;
  Process? _process;
  HostRecordingBackend? _hostRecording;
  void Function()? _cancelSource;
  bool _cancelStarting = false;
  late String _localPath;
  String? _harmonyFileName;
  String? _adbRemotePath;

  bool get _mayStart => ref.mounted && !_cancelStarting;

  /// 设备端录制有三分钟时限，批量录制沿用同一停止时间。
  bool get hasDeviceTimeLimit => _process != null || _harmonyFileName != null;

  /// 页面在启动中关闭时取消采集，直到原启动请求退出后才允许下一次录制。
  bool cancelStarting() {
    if (!ref.mounted || !state.isStarting) return false;
    _cancelStarting = true;
    _cancelSource?.call();
    _cancelSource = null;
    return true;
  }

  @override
  ScreenRecordState build() {
    ref.onDispose(() {
      _timer?.cancel();
      _cancelSource?.call();
    });
    return _idle;
  }

  Future<void> start({int? displayId}) async {
    if (state.isActive) return;
    state = const ScreenRecordState(
      isRecording: false,
      durationSeconds: 0,
      isStarting: true,
    );
    try {
      final settings = ref.read(appSettingsProvider);
      final isHarmony = ref
          .read(deviceRegistryProvider)
          .any((device) => device.id == deviceId && device.isHarmony);
      _localPath = ref
          .read(hostPlatformServiceProvider)
          .generateRecordPath(settings.screenshotSavePath, deviceId);
      await File(_localPath).parent.create(recursive: true);
      if (!_mayStart) return;

      final timestamp = DateTime.now().microsecondsSinceEpoch;
      if (isHarmony) {
        final hdc = ref.read(hdcServiceProvider);
        final name = 'anydeck_record_$timestamp.mp4';
        final result = await hdc.startScreenRecord(deviceId, name);
        if (!result.isSuccess) throw Exception(result.message);
        void cancel() => hdc.stopScreenRecord(deviceId).ignore();
        if (!_mayStart) {
          await hdc.stopScreenRecord(deviceId);
          return;
        }
        _harmonyFileName = name;
        _cancelSource = cancel;
      } else {
        final adb = ref.read(adbServiceProvider);
        // 虚拟副屏始终走设备端录制，避免录到主屏。
        final useHost =
            displayId == null &&
            ((HostMediaCapabilities.current.recording && settings.forceHostRecording) ||
                !await adb.isScreenRecordSupported(deviceId));
        if (!_mayStart) return;
        if (useHost) {
          if (!HostMediaCapabilities.current.recording) {
            throw UnsupportedError('screenrecord');
          }
          final host = _hostRecording = ref.read(hostRecordingFactoryProvider)(
            deviceId,
            _localPath,
          );
          _cancelSource = () {
            host.cancel();
            host.stop().ignore();
          };
          await host.start();
          if (!_mayStart) return;
          unawaited(
            host.exited.then((error) {
              if (!ref.mounted || _hostRecording != host || state.isStopping) {
                return;
              }
              if (error == null) {
                unawaited(_finish(automatic: true));
              } else {
                host.stop().ignore();
                _reset(error: error);
              }
            }),
          );
        } else {
          // 每次录制使用自己的临时文件，拉取失败后仍可从设备取回原片。
          final remotePath = '/sdcard/anydeck_screenrecord_$timestamp.mp4';
          final process = displayId == null
              ? await adb.startScreenRecord(deviceId, remotePath)
              : await adb.startDisplayScreenRecord(
                  deviceId,
                  remotePath,
                  displayId,
                );
          void cancel() {
            adb.stopScreenRecord(deviceId, remotePath: remotePath).ignore();
            process.kill();
          }

          if (!_mayStart) {
            cancel();
            return;
          }
          _adbRemotePath = remotePath;
          _process = process;
          _cancelSource = cancel;
          await _watchAdbStartup(process);
          if (!_mayStart) return;
        }
      }

      state = const ScreenRecordState(isRecording: true, durationSeconds: 0);
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        state = state.copyWith(durationSeconds: timer.tick);
        if (_hostRecording == null && timer.tick >= 180) {
          unawaited(_finish(automatic: true));
        }
      });
    } catch (_) {
      if (_cancelStarting) return;
      if (ref.mounted) {
        _cancelSource?.call();
        _reset();
      }
      rethrow;
    } finally {
      if (_cancelStarting && ref.mounted) _reset();
    }
  }

  /// Android 可能先于本地计时器到达系统时限，正常退出也要拉取视频。
  Future<void> _watchAdbStartup(Process process) async {
    unawaited(process.stdout.drain<void>());
    var message = '';
    process.stderr.transform(const Utf8Decoder(allowMalformed: true)).listen((
      text,
    ) {
      final tail = message + text;
      message = tail.length > 4096 ? tail.substring(tail.length - 4096) : tail;
    });
    int? exitCode;
    String exitMessage(int code) => message.trim().isEmpty
        ? 'screenrecord exited with code $code'
        : message.trim();
    unawaited(
      process.exitCode.then((code) {
        exitCode = code;
        if (!ref.mounted || _process != process || !state.isCapturing) return;
        if (code == 0) {
          unawaited(_finish(automatic: true, processExited: true));
        } else {
          _reset(error: exitMessage(code));
        }
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (exitCode case final code?) throw StateError(exitMessage(code));
  }

  /// 等待录屏收尾和文件转存，成功时返回电脑上实际可用的路径。
  Future<String?> stop() => _finish();

  Future<String?> _finish({
    bool automatic = false,
    bool processExited = false,
  }) async {
    if (!state.isCapturing) return null;
    state = state.copyWith(isStopping: true);
    _timer?.cancel();
    // 收尾已接管会话，窗口此时销毁也不应再次向设备发送停止指令。
    _cancelSource = null;
    final notices = ref.read(savedRecordingsProvider.notifier);
    String? savedPath;
    String? error;
    try {
      final host = _hostRecording;
      if (host != null) {
        _markSaving();
        await host.stop();
      } else {
        await _saveDeviceRecording(processExited: processExited);
      }
      savedPath = _localPath;
      notices.add(savedPath);
      return savedPath;
    } catch (e) {
      if (!automatic) rethrow;
      error = e.toString();
      return null;
    } finally {
      if (ref.mounted) {
        _reset(savedPath: savedPath, error: error);
      }
    }
  }

  /// 先下载到同目录临时文件，成功后才公布 MP4 并删除 Android 设备上的原片。
  Future<void> _saveDeviceRecording({required bool processExited}) async {
    final partial = File('$_localPath.part');
    final destination = _localPath;
    try {
      final harmonyName = _harmonyFileName;
      if (harmonyName != null) {
        final hdc = ref.read(hdcServiceProvider);
        final stopped = await hdc.stopScreenRecord(deviceId);
        if (!stopped.isSuccess) throw Exception(stopped.message);
        await Future<void>.delayed(const Duration(milliseconds: 500));
        _markSaving();
        await hdc.receiveScreenRecord(deviceId, harmonyName, partial.path);
        await partial.rename(destination);
        return;
      }

      final files = ref.read(fileManagerServiceProvider);
      final remotePath = _adbRemotePath!;
      final process = _process!;
      if (!processExited) {
        try {
          final stopped = await ref
              .read(adbServiceProvider)
              .stopScreenRecord(deviceId, remotePath: remotePath);
          if (!stopped.isSuccess) throw Exception(stopped.message);
          await process.exitCode.timeout(const Duration(seconds: 5));
        } catch (_) {
          process.kill();
          rethrow;
        }
      }
      _markSaving();
      final result = await files.pull(deviceId, remotePath, partial.path);
      if (!result.isSuccess) throw Exception('$remotePath: ${result.message}');
      await partial.rename(destination);
      // 文件已经保存；设备拔线导致的临时文件清理失败不影响本地结果。
      try {
        await files.delete(deviceId, remotePath);
      } catch (_) {}
    } catch (_) {
      if (await partial.exists()) await partial.delete();
      rethrow;
    }
  }

  void _markSaving() {
    if (ref.mounted) state = state.copyWith(isSaving: true);
  }

  void _reset({String? savedPath, String? error}) {
    _cancelStarting = false;
    _timer?.cancel();
    _timer = null;
    _process = null;
    _hostRecording = null;
    _cancelSource = null;
    _adbRemotePath = null;
    _harmonyFileName = null;
    state = ScreenRecordState(
      isRecording: false,
      durationSeconds: 0,
      savedPath: savedPath,
      error: error,
    );
  }
}

final screenRecordProvider =
    NotifierProvider.family<ScreenRecordNotifier, ScreenRecordState, String>(
      ScreenRecordNotifier.new,
    );
