import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ios/ios_mirror_service.dart';
import '../../../core/ios/windows_ios_usb.dart';
import '../../../core/providers/app_providers.dart';
import '../../../features/ios/widgets/ios_control_bar.dart';
import '../../l10n/app_localizations.dart';
import '../../settings/app_settings_controller.dart';
import '../../widget/app_toast.dart';
import 'mirror_recording_control.dart';
import 'mirror_toolbar_button.dart';
import 'mirror_whiteboard_controls.dart';
import '../../../features/control/whiteboard/mirror_whiteboard_controller.dart';

/// iOS 投屏工具栏：deviceId 路由 WDA，两个截图回调复用窗口的复制/保存流程。
/// 示例：由 MirrorFloatingToolbar 在 iOS 分支传入当前设备与截图回调。
/// 仅显示已接入的能力，截图独立于 WDA，音量不附加 Android 长按行为。
class IosMirrorToolbar extends ConsumerStatefulWidget {
  const IosMirrorToolbar({
    super.key,
    required this.deviceId,
    required this.onScreenshot,
    required this.onSaveScreenshot,
    this.isAirplay = false,
    this.airplayHandle,
    this.whiteboard,
  });

  final String deviceId;
  final VoidCallback onScreenshot;
  final VoidCallback onSaveScreenshot;
  final bool isAirplay;
  final int? airplayHandle;
  final MirrorWhiteboardController? whiteboard;

  @override
  ConsumerState<IosMirrorToolbar> createState() => _IosMirrorToolbarState();
}

class _IosMirrorToolbarState extends ConsumerState<IosMirrorToolbar> {
  bool _showingError = false;
  bool _recordBusy = false;
  Future<void> Function()? _finishRecording;
  String? _requestedPath;
  bool get _recording => _finishRecording != null;
  static const _airplayChannel = MethodChannel('anydeck/rust_texture');

  @override
  void didUpdateWidget(covariant IosMirrorToolbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_recording && (oldWidget.isAirplay != widget.isAirplay ||
        oldWidget.airplayHandle != widget.airplayHandle ||
        oldWidget.deviceId != widget.deviceId)) {
      _stopRecording();
    }
  }

  @override
  void dispose() {
    if (!_recordBusy) _finishRecording?.call().ignore();
    super.dispose();
  }

  Future<void> _toggleRecording() async {
    if (_recordBusy) return;
    if (_recording) {
      await _stopRecording();
      return;
    }
    setState(() => _recordBusy = true);
    final deviceId = widget.deviceId;
    final airplayHandle = widget.isAirplay ? widget.airplayHandle : null;
    final usbMirror = ref.read(iosDeviceServiceProvider).usbMirror;
    final notices = ref.read(savedRecordingsProvider.notifier);
    try {
      final settings = ref.read(appSettingsProvider);
      final path = ref.read(hostPlatformServiceProvider)
          .generateRecordPath(settings.screenshotSavePath, deviceId)
          .replaceFirst(RegExp(r'\.mp4$'), Platform.isWindows ? '.mp4' : '.mov');
      if (Platform.isWindows && airplayHandle != null) {
        await WindowsIosRecording.start(airplayHandle, path);
      } else if (widget.isAirplay) {
        final handle = airplayHandle;
        if (handle == null) throw StateError('airplayRecordingUnavailable');
        await _airplayChannel.invokeMethod<void>('startRecording', {
          'handle': handle,
          'path': path,
        });
      } else {
        await usbMirror.startRecording(deviceId, path);
      }

      // 绑定本次采集源。工具栏被收起或切换源时，仍发布原生收尾返回的文件。
      Future<void> finish() async {
        final saved = airplayHandle == null
            ? await usbMirror.stopRecording(deviceId)
            : Platform.isWindows
            ? await WindowsIosRecording.stop(airplayHandle)
            : await _airplayChannel.invokeMethod<String>(
                'stopRecording', {'handle': airplayHandle},
              );
        if (saved == null || saved.isEmpty) {
          throw StateError('iosRecordingFileUnavailable');
        }
        notices.add(saved);
      }

      if (mounted && widget.deviceId == deviceId &&
          widget.isAirplay == (airplayHandle != null) &&
          widget.airplayHandle == airplayHandle) {
        if (!ref.read(savedRecordingsProvider).contains(path)) {
          setState(() {
            _requestedPath = path;
            _finishRecording = finish;
          });
        }
      } else {
        await finish();
      }
    } catch (error) {
      if (mounted) {
        AppToast.show(context,
            context.l10n.t('recordFailed').replaceAll('{error}', '$error'),
            isError: true);
      }
    } finally {
      if (mounted) setState(() => _recordBusy = false);
    }
  }

  Future<void> _stopRecording() async {
    final finish = _finishRecording;
    if (_recordBusy || finish == null) return;
    setState(() => _recordBusy = true);
    try {
      await finish();
    } catch (error) {
      if (mounted) {
        AppToast.show(context,
            context.l10n.t('recordFailed').replaceAll('{error}', '$error'),
            isError: true);
      }
    } finally {
      _finishRecording = null;
      _requestedPath = null;
      if (mounted) setState(() => _recordBusy = false);
    }
  }

  /// 以采集端实际回读的音量提示用户，达到上下限时也给出反馈。
  Future<void> _adjustVolume(bool increase) async {
    final id = widget.deviceId;
    try {
      final percent = await ref
          .read(iosDeviceServiceProvider)
          .usbMirror
          .adjustVolume(id, increase: increase);
      if (!mounted || widget.deviceId != id || widget.isAirplay) return;
      if (percent == null) throw StateError('iosUsbCaptureStopped');
      AppToast.show(
        context,
        '${context.l10n.t('iosAudioForwarding')} $percent%',
        type: AppToastType.info,
      );
    } catch (error) {
      if (mounted && widget.deviceId == id && !widget.isAirplay) {
        await _showError(error.toString());
      }
    }
  }

  Future<void> _showError(String error) async {
    if (_showingError || !mounted || error.isEmpty) return;
    _showingError = true;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.l10n.t('error')),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 420),
          child: SingleChildScrollView(
            child: SelectableText(iosControlErrorText(dialogContext, error)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(dialogContext.l10n.t('close')),
          ),
        ],
      ),
    );
    _showingError = false;
  }

  @override
  Widget build(BuildContext context) {
    // 采集端自行交付 MOV 时还原对应工具栏，避免再次停止已经结束的录制。
    ref.listen(savedRecordingsProvider, (_, paths) {
      final path = _requestedPath;
      if (path != null && !_recordBusy && paths.contains(path)) {
        setState(() {
          _requestedPath = null;
          _finishRecording = null;
        });
      }
    });
    final control = ref.watch(
      iosControlProvider(
        widget.deviceId,
      ).select((state) => (ready: state.ready, busy: state.busy)),
    );
    ref.listen<String?>(
      iosControlProvider(widget.deviceId).select((state) => state.error),
      (_, error) => _showError(error ?? ''),
    );
    ref.listen<String>(
      iosUsbFrameProvider(
        widget.deviceId,
      ).select((data) => '${data['error'] ?? ''}'),
      (_, error) => _showError(error),
    );
    // USB 有播放输出时直接调节本窗口；其余情况保留手机端 WDA 按键。
    final usbAudio = !widget.isAirplay && ref.watch(
      iosUsbFrameProvider(widget.deviceId).select(
        (data) => data['audioPreviewActive'] == true,
      ),
    );
    final canControl = control.ready && !control.busy;
    void perform(String action, [Map<String, dynamic> args = const {}]) {
      ref
          .read(iosControlProvider(widget.deviceId).notifier)
          .perform(action, args);
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: SingleChildScrollView(
        scrollDirection: Axis.vertical,
        child: Column(
          mainAxisSize: MainAxisSize.min,
        children: [
                  MirrorToolbarButton(
                    icon: const MirrorToolIcon(MirrorToolIcons.lock),
                    tooltip: context.l10n.t('iosLock'),
                    shortcut: MirrorShortcut.power,
                    onPressed: canControl ? () => perform('lock') : null,
                  ),
                  for (final button in [
                    (MirrorToolIcons.volume2, 'volumeUp'),
                    (MirrorToolIcons.volume1, 'volumeDown'),
                    (MirrorToolIcons.circle, 'home'),
                  ])
                    MirrorToolbarButton(
                      icon: MirrorToolIcon(button.$1),
                      tooltip: context.l10n.t(button.$2),
                      shortcut: MirrorShortcut.values.firstWhere((action) => action.name == button.$2),
                      onPressed: usbAudio && button.$2 != 'home'
                          ? () => _adjustVolume(button.$2 == 'volumeUp')
                          : canControl
                          ? () => perform('button', {'name': button.$2})
                          : null,
                    ),
                  MirrorToolbarButton(
                    icon: const MirrorToolIcon(MirrorToolIcons.type),
                    tooltip: context.l10n.t('getClipboardInput'),
                    shortcut: MirrorShortcut.inputClipboard,
                    onPressed: canControl
                        ? () async {
                            final data = await Clipboard.getData(
                              Clipboard.kTextPlain,
                            );
                            if (!context.mounted) return;
                            final text = data?.text;
                            if (text == null || text.isEmpty) {
                              AppToast.show(
                                context,
                                context.l10n.t('clipboardEmpty'),
                                type: AppToastType.warning,
                              );
                              return;
                            }
                            perform('text', {'text': text});
                          }
                        : null,
                  ),
                  MirrorToolbarButton(
                    icon: const MirrorToolIcon(MirrorToolIcons.camera),
                    tooltip: context.l10n.t('screenshotTooltip'),
                    shortcut: MirrorShortcut.screenshot,
                    longPressShortcut: MirrorShortcut.saveScreenshot,
                    onPressed: widget.onScreenshot,
                    onLongPress: widget.onSaveScreenshot,
                  ),
                  MirrorRecordingControl(
                    buttonKey: const ValueKey('ios-usb-record-toggle'),
                    recording: _recording,
                    startTooltip: context.l10n.t(
                      widget.isAirplay ? 'iosAirplayRecord' : 'iosUsbRecord',
                    ),
                    onPressed: _recordBusy ||
                            (widget.isAirplay
                                ? widget.airplayHandle == null
                                : ref.watch(activeIosMirrorProvider(widget.deviceId)) == null)
                        ? null : _toggleRecording,
                  ),
                  if (widget.whiteboard != null)
                    MirrorWhiteboardControls(controller: widget.whiteboard!),
                  const SizedBox(width: 6),
                  MirrorToolbarButton(
                    key: const ValueKey('ios-control-toggle'),
                    onPressed: () => perform(
                      control.ready || control.busy ? 'stop' : 'start',
                    ),
                    icon: control.busy
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : MirrorToolIcon(
                            control.ready
                                ? MirrorToolIcons.mouse
                                : MirrorToolIcons.pointer,
                          ),
                    tooltip: context.l10n.t(
                      control.busy
                          ? 'iosCancelControl'
                          : control.ready
                          ? 'iosStopControl'
                          : 'iosStartControl',
                    ),
                  ),
        ],
        ),
      ),
    );
  }
}
