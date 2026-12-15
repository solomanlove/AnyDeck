import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/device_info/device_display_frame.dart';
import '../../core/providers/app_providers.dart';
import '../../core/scrcpy/embedded_scrcpy_service.dart';
import '../../app/settings/app_settings_controller.dart';
import 'controller/mirror_input_controller.dart';
import 'embedded_scrcpy_geometry.dart';
import 'embedded_scrcpy_texture_surface.dart';
import '../../core/ios/ios_mirror_service.dart';
import '../../core/harmony/harmony_mirror_service.dart';
import 'ios_mirror_viewer.dart';
import 'recorder/controller/mouse_track_recorder_controller.dart';
import 'recorder/widgets/mouse_track_overlay.dart';
import 'widgets/mirror_keyboard_input.dart';
import 'whiteboard/mirror_whiteboard_canvas.dart';
import 'whiteboard/mirror_whiteboard_controller.dart';

/// 显示 [deviceId] 的投屏画面并转发输入，支持全屏 ESC、尺寸回调和本地白板。
class EmbeddedScrcpyViewer extends ConsumerStatefulWidget {
  const EmbeddedScrcpyViewer({
    super.key,
    required this.deviceId,
    this.isFullScreen = false,
    this.onEscapePressed,
    this.isHarmony = false,
    this.onVideoSizeChanged,
    this.onIosVideoGeometryChanged,
    this.whiteboard,
  });

  final String deviceId;
  final bool isFullScreen;
  final VoidCallback? onEscapePressed;
  final bool isHarmony;
  final void Function(int width, int height)? onVideoSizeChanged;
  final void Function(int width, int height, Size viewport)?
      onIosVideoGeometryChanged;
  final MirrorWhiteboardController? whiteboard;

  @override
  ConsumerState<EmbeddedScrcpyViewer> createState() =>
      _EmbeddedScrcpyViewerState();
}

class _EmbeddedScrcpyViewerState extends ConsumerState<EmbeddedScrcpyViewer> {
  final GlobalKey _textureKey = GlobalKey();

  int? _videoWidth;
  int? _videoHeight;
  DeviceDisplayFrame? _displayFrame;
  int? _activeTextureId;
  Timer? _sizePollTimer;
  Timer? _autoPowerOffTimer;
  int _sizePollTick = 0;
  bool _isPollingSize = false;

  // Track pointers to ignore (e.g. right-click or middle-click)
  final Set<int> _ignoredPointers = {};

  // Track the last pan offset for trackpad scrolling
  Offset _lastPanOffset = Offset.zero;

  late MirrorInputController _input;

  @override
  void dispose() {
    _autoPowerOffTimer?.cancel();
    _sizePollTimer?.cancel();
    super.dispose();
  }

  void _startAutoPowerOffTimer() {
    if (_autoPowerOffTimer?.isActive ?? false) {
      return;
    }
    stdout.writeln('[AutoPowerOff] Timer scheduled.');
    _autoPowerOffTimer = Timer(const Duration(seconds: 1), () async {
      if (!mounted) return;
      stdout.writeln('[AutoPowerOff] Timer triggered. toggling screen power off.');
      ref.read(screenPowerOffProvider(widget.deviceId).notifier).toggleScreenPower(true);
    });
  }

  void _startSizePolling() {
    _sizePollTimer?.cancel();
    _sizePollTimer = Timer.periodic(const Duration(milliseconds: 100), (
      timer,
    ) async {
      if (!mounted) {
        timer.cancel();
        return;
      }

      final isOnline = ref.read(deviceOnlineProvider(widget.deviceId));
      if (!isOnline) {
        timer.cancel();
        _sizePollTimer = null;
        return;
      }

      if (_isPollingSize) return;
      _isPollingSize = true;
      try {
        var changed = false;
        var hasVideoSize = false;
        final size = _input.isHarmony
            ? ref.read(harmonyMirrorServiceProvider).getVideoSize(widget.deviceId)
            : ref.read(embeddedScrcpyServiceProvider).getVideoSize(widget.deviceId);
        if (size != null && size['width']! > 0 && size['height']! > 0) {
          hasVideoSize = true;
          if (_videoWidth != size['width'] || _videoHeight != size['height']) {
            _videoWidth = size['width'];
            _videoHeight = size['height'];
            debugPrint(
              '[EmbeddedScrcpy] Video size changed: '
              '${_videoWidth}x$_videoHeight texture=$_activeTextureId',
            );
            changed = true;
            widget.onVideoSizeChanged?.call(size['width']!, size['height']!);
          }
        }

        // 解码帧尺寸是渲染和触控的 source-of-truth；仅在首帧尚未到达且非鸿蒙设备时
        // 每秒读取一次 displayFrame 作为占位比例，避免持续执行 dumpsys display。
        if (!_input.isHarmony && !hasVideoSize && _sizePollTick % 10 == 0) {
          final displayFrame = await DeviceDisplayFrame.read(
            ref.read(adbServiceProvider),
            widget.deviceId,
          );
          if (displayFrame != null &&
              (_displayFrame?.width != displayFrame.width ||
                  _displayFrame?.height != displayFrame.height ||
                  _displayFrame?.rotation != displayFrame.rotation)) {
            _displayFrame = displayFrame;
            changed = true;
          }
        }

        _sizePollTick++;
        if (changed && mounted) {
          setState(() {});
        }
      } catch (e) {
        // Ignored
      } finally {
        _isPollingSize = false;
      }
    });
  }

  void _resetStreamGeometryIfNeeded(int? textureId) {
    if (_activeTextureId == textureId) return;
    _activeTextureId = textureId;
    _videoWidth = null;
    _videoHeight = null;
    _displayFrame = null;
    _sizePollTick = 0;
    _ignoredPointers.clear();

    _sizePollTimer?.cancel();
    _sizePollTimer = null;

    if (textureId != null) _startSizePolling();
  }

  List<int>? _mapPointerToVideo(PointerEvent event, String? resolution) {
    final renderBox =
        _textureKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) return null;

    return ScrcpyVideoGeometry.mapPointerToVideo(
      event: event,
      renderBox: renderBox,
      resolution: resolution,
      videoWidth: _videoWidth,
      videoHeight: _videoHeight,
    );
  }

  Uint8List _serializeTouchEvent({
    required int action,
    required int pointerId,
    required int x,
    required int y,
    required int screenWidth,
    required int screenHeight,
    required int pressure,
    required int buttons,
  }) {
    final buffer = ByteData(32);
    buffer.setUint8(0, 2); // type = 2 (touch)
    buffer.setUint8(1, action);
    buffer.setUint64(2, pointerId, Endian.big);
    buffer.setUint32(10, x, Endian.big);
    buffer.setUint32(14, y, Endian.big);
    buffer.setUint16(18, screenWidth, Endian.big);
    buffer.setUint16(20, screenHeight, Endian.big);
    buffer.setUint16(22, pressure, Endian.big);
    buffer.setUint32(24, 0, Endian.big); // actionButton = 0
    buffer.setUint32(28, buttons, Endian.big);
    return buffer.buffer.asUint8List(0, 32);
  }

  int _floatToFixedPoint(double val) {
    if (val >= 1.0) return 32767;
    if (val <= -1.0) return -32768;
    return (val * (val < 0 ? 32768 : 32767)).toInt();
  }

  Uint8List _serializeScrollEvent({
    required int x,
    required int y,
    required int screenWidth,
    required int screenHeight,
    required double hScroll,
    required double vScroll,
  }) {
    final buffer = ByteData(21);
    buffer.setUint8(0, 3); // type = 3 (scroll)
    buffer.setUint32(1, x, Endian.big);
    buffer.setUint32(5, y, Endian.big);
    buffer.setUint16(9, screenWidth, Endian.big);
    buffer.setUint16(11, screenHeight, Endian.big);
    buffer.setInt16(13, _floatToFixedPoint(hScroll), Endian.big);
    buffer.setInt16(15, _floatToFixedPoint(vScroll), Endian.big);
    buffer.setUint32(17, 0, Endian.big); // buttons
    return buffer.buffer.asUint8List(0, 21);
  }

  void _sendTouchEvent(PointerEvent event, int action, String? resolution) {
    final mapped = _mapPointerToVideo(event, resolution);
    if (mapped == null) return;
    final x = mapped[0];
    final y = mapped[1];
    final realW = mapped[2];
    final realH = mapped[3];

    // 同步给鼠标路径录制器（若当前设备处于录制状态）
    ref.read(mouseTrackRecorderProvider(widget.deviceId).notifier).recordTouch(
          action: action,
          x: x,
          y: y,
          screenWidth: realW,
          screenHeight: realH,
          pressure: event.pressure > 0 ? event.pressure : 1.0,
        );

    final message = _serializeTouchEvent(
      action: action,
      pointerId: 0,
      x: x,
      y: y,
      screenWidth: realW,
      screenHeight: realH,
      pressure: event.pressure > 0 ? (event.pressure * 65535).toInt() : 65535,
      buttons: 0,
    );

    _input.sendControl(message, tag: 'Touch');
  }

  void _sendScrollEvent(PointerScrollEvent event, String? resolution) {
    final mapped = _mapPointerToVideo(event, resolution);
    if (mapped == null) return;
    final x = mapped[0];
    final y = mapped[1];
    final realW = mapped[2];
    final realH = mapped[3];

    // In scrcpy scroll delta is normalized between -1.0 and 1.0.
    final hScroll = (event.scrollDelta.dx / 40.0).clamp(-1.0, 1.0);
    final vScroll = (-event.scrollDelta.dy / 40.0).clamp(
      -1.0,
      1.0,
    ); // Android scroll is inverted

    // 同步给鼠标路径录制器（若当前设备处于录制状态）
    ref.read(mouseTrackRecorderProvider(widget.deviceId).notifier).recordScroll(
          x: x,
          y: y,
          screenWidth: realW,
          screenHeight: realH,
          hScroll: hScroll,
          vScroll: vScroll,
        );

    debugPrint(
      '[EmbeddedScrcpy] Scroll: x=$x, y=$y, realW=$realW, realH=$realH, hScroll=$hScroll, vScroll=$vScroll, polledSize=${_videoWidth}x$_videoHeight',
    );

    final message = _serializeScrollEvent(
      x: x,
      y: y,
      screenWidth: realW,
      screenHeight: realH,
      hScroll: hScroll,
      vScroll: vScroll,
    );

    _input.sendControl(message, tag: 'Scroll');
  }

  void _handlePointerDown(PointerDownEvent event, String? resolution) {
    if (widget.whiteboard?.active ?? false) return;

    final settings = ref.read(appSettingsProvider);
    stdout.writeln('[AutoPowerOff] Pointer down. autoPowerOffScreen=${settings.autoPowerOffScreen}, isScreenOff=${ref.read(screenPowerOffProvider(widget.deviceId))}');
    if (settings.autoPowerOffScreen) {
      final isScreenOff = ref.read(screenPowerOffProvider(widget.deviceId));
      if (!isScreenOff) {
        _startAutoPowerOffTimer();
      }
    }

    if (event.buttons == kSecondaryMouseButton) {
      _ignoredPointers.add(event.pointer);
      ref
          .read(deviceActionServiceProvider)
          .keyEvent(widget.deviceId, 4); // KEYCODE_BACK
      debugPrint('[EmbeddedScrcpy] Intercepted right click -> Back');
      return;
    }
    if (event.buttons == kMiddleMouseButton) {
      _ignoredPointers.add(event.pointer);
      ref
          .read(deviceActionServiceProvider)
          .keyEvent(widget.deviceId, 3); // KEYCODE_HOME
      debugPrint('[EmbeddedScrcpy] Intercepted middle click -> Home');
      return;
    }
    _sendTouchEvent(event, 0, resolution); // DOWN
  }

  void _handlePointerMove(PointerMoveEvent event, String? resolution) {
    if (widget.whiteboard?.active ?? false) return;
    if (_ignoredPointers.contains(event.pointer)) {
      return;
    }
    _sendTouchEvent(event, 2, resolution); // MOVE
  }

  void _handlePointerUp(PointerUpEvent event, String? resolution) {
    if (widget.whiteboard?.active ?? false) return;
    if (_ignoredPointers.contains(event.pointer)) {
      _ignoredPointers.remove(event.pointer);
      return;
    }
    _sendTouchEvent(event, 1, resolution); // UP
  }

  void _handlePointerCancel(PointerCancelEvent event, String? resolution) {
    if (widget.whiteboard?.active ?? false) return;
    if (_ignoredPointers.contains(event.pointer)) {
      _ignoredPointers.remove(event.pointer);
      return;
    }
    _sendTouchEvent(event, 3, resolution); // CANCEL
  }

  void _handlePanZoomStart(PointerPanZoomStartEvent event) {
    _lastPanOffset = Offset.zero;
  }

  void _handlePanZoomUpdate(
    PointerPanZoomUpdateEvent event,
    String? resolution,
  ) {
    final delta = event.pan - _lastPanOffset;
    _lastPanOffset = event.pan;

    if (delta.dx == 0 && delta.dy == 0) return;

    final mapped = _mapPointerToVideo(event, resolution);
    if (mapped == null) return;
    final x = mapped[0];
    final y = mapped[1];
    final realW = mapped[2];
    final realH = mapped[3];

    // Scale delta similarly to scrollDelta
    final hScroll = (delta.dx / 40.0).clamp(-1.0, 1.0);
    final vScroll = (-delta.dy / 40.0).clamp(
      -1.0,
      1.0,
    ); // Android scroll is inverted

    debugPrint(
      '[EmbeddedScrcpy] PanScroll: x=$x, y=$y, realW=$realW, realH=$realH, hScroll=$hScroll, vScroll=$vScroll',
    );

    final message = _serializeScrollEvent(
      x: x,
      y: y,
      screenWidth: realW,
      screenHeight: realH,
      hScroll: hScroll,
      vScroll: vScroll,
    );

    _input.sendControl(message, tag: 'PanScroll');
  }

  @override
  Widget build(BuildContext context) {
    final registeredDevices = ref.watch(deviceRegistryProvider);
    final isIos = registeredDevices.any((d) => d.id == widget.deviceId && d.isIos) ||
        (widget.deviceId.length == 40 && !widget.deviceId.contains(RegExp(r'[^a-fA-F0-9]'))) ||
        (widget.deviceId.length == 25 && widget.deviceId.indexOf('-') == 8);

    if (isIos) {
      final port = ref.watch(activeIosMirrorProvider(widget.deviceId));
      if (port == null) {
        return const Center(child: CircularProgressIndicator());
      }
      return IosMirrorViewer(
        deviceId: widget.deviceId,
        port: port,
        onVideoGeometryChanged: widget.onIosVideoGeometryChanged,
        whiteboard: widget.whiteboard,
      );
    }

    final isHarmony = widget.isHarmony ||
        widget.deviceId.startsWith('harmony:') ||
        ref.watch(activeHarmonyMirrorProvider(widget.deviceId)) != null ||
        ref.read(harmonyMirrorServiceProvider).isActive(widget.deviceId) ||
        registeredDevices.any((d) => d.id == widget.deviceId && d.isHarmony);
    _input = MirrorInputController(
      ref,
      widget.deviceId,
      isHarmony: isHarmony,
      whiteboard: widget.whiteboard,
    );

    final textureId = isHarmony
        ? ref.watch(activeHarmonyMirrorProvider(widget.deviceId))
        : ref.watch(activeEmbeddedMirrorProvider(widget.deviceId));
    _resetStreamGeometryIfNeeded(textureId);
    final overviewAsync = ref.watch(deviceOverviewProvider(widget.deviceId));

    if (textureId == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final resolution = overviewAsync.maybeWhen(
      data: (overview) => overview.physicalResolution,
      orElse: () => null,
    );
    final aspectRatio = ScrcpyVideoGeometry.resolveDisplayAwareAspectRatio(
      videoWidth: _videoWidth,
      videoHeight: _videoHeight,
      displayFrame: _displayFrame,
      fallbackResolution: resolution,
    );

    return Container(
      color: const Color(0xff121212),
      alignment: Alignment.center,
      child: MirrorKeyboardInput(
        key: ValueKey((widget.deviceId, textureId)),
        input: _input,
        isFullScreen: widget.isFullScreen,
        onEscapePressed: widget.onEscapePressed,
        children: [
          EmbeddedScrcpyTextureSurface(
            key: ValueKey('$textureId:${_videoWidth}x$_videoHeight'),
            textureKey: _textureKey,
            textureId: textureId,
            aspectRatio: aspectRatio,
            onPointerDown: (e) => _handlePointerDown(e, resolution),
            onPointerMove: (e) => _handlePointerMove(e, resolution),
            onPointerUp: (e) => _handlePointerUp(e, resolution),
            onPointerCancel: (e) => _handlePointerCancel(e, resolution),
            onPointerPanZoomStart: _handlePanZoomStart,
            onPointerPanZoomUpdate: (e) => _handlePanZoomUpdate(e, resolution),
            onPointerSignal: (signal) {
              if (signal is PointerScrollEvent) {
                _sendScrollEvent(signal, resolution);
              }
            },
            overlay: Stack(
              fit: StackFit.expand,
              children: [
                MouseTrackOverlay(deviceId: widget.deviceId),
                if (widget.whiteboard != null)
                  MirrorWhiteboardCanvas(controller: widget.whiteboard!),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
