import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/settings/app_settings.dart';
import '../../../app/settings/app_settings_controller.dart';
import '../recorder/widgets/mouse_track_overlay.dart';
import '../whiteboard/mirror_whiteboard_canvas.dart';
import '../whiteboard/mirror_whiteboard_controller.dart';
import 'mirror_bounds.dart';

/// Android 与鸿蒙共用图层顺序，白板优先接收绘制事件。
Widget buildMirrorLayers(
  String deviceId,
  bool harmony,
  Size pixels,
  MirrorWhiteboardController? whiteboard,
) => Stack(
  fit: StackFit.expand,
  children: [
    MouseTrackOverlay(deviceId: deviceId),
    MirrorGuides(deviceId: deviceId, harmony: harmony, pixels: pixels),
    if (whiteboard != null) MirrorWhiteboardCanvas(controller: whiteboard),
  ],
);

/// 放在视频 Texture 上方、白板下方，监听电脑指针，不参与手势竞争。
/// [pixels] 为视频像素尺寸，传入 [deviceId] 才读取布局。AirPlay 无设备控制通道。
/// [ios] 和 [harmony] 指定布局来源，iOS 的 [ready] 表示 WDA 已连接。
class MirrorGuides extends ConsumerWidget {
  const MirrorGuides({
    super.key,
    required this.pixels,
    this.deviceId,
    this.ios = false,
    this.harmony = false,
    this.ready = true,
  });
  final Size pixels;
  final String? deviceId;
  final bool ios, harmony, ready;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mask = ref.watch(appSettingsProvider.select((s) => s.mirrorGuides));
    if (mask == 0 || pixels.isEmpty) return const SizedBox.shrink();
    final bounds = MirrorGuide.bounds.enabled(mask);
    final source = (
      id: deviceId ?? '',
      pixels: pixels,
      ios: ios,
      harmony: harmony,
    );
    final snapshot = bounds && ready && deviceId != null
        ? ref.watch(mirrorBoundsProvider(source))
        : null;
    final colors = Theme.of(context).colorScheme;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (snapshot?.value case final rects?)
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _BoundsPainter(rects, colors.primary),
              ),
            ),
          ),
        if (bounds && snapshot?.value == null && snapshot?.isLoading != true)
          IgnorePointer(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: ColoredBox(
                color: colors.surface,
                child: Text(
                  context.l10n.t('mirrorBoundsUnavailable'),
                  style: TextStyle(color: colors.onSurface),
                ),
              ),
            ),
          ),
        if (MirrorGuide.touches.enabled(mask) ||
            MirrorGuide.pointer.enabled(mask))
          _PointerLayer(
            key: ValueKey((source, mask)),
            mask: mask,
            pixels: pixels,
          ),
      ],
    );
  }
}

/// 只在局部更新指针；短按松手后保留片刻，便于看清点击位置。
class _PointerLayer extends StatefulWidget {
  const _PointerLayer({super.key, required this.mask, required this.pixels});
  final int mask;
  final Size pixels;
  @override
  State<_PointerLayer> createState() => _PointerLayerState();
}

class _PointerLayerState extends State<_PointerLayer> {
  final trail = <Offset>[];
  Offset? point;
  int? active;
  Timer? clear;
  bool get pointer => MirrorGuide.pointer.enabled(widget.mask);

  void reset() {
    clear?.cancel();
    setState(() {
      active = null;
      point = null;
      trail.clear();
    });
  }

  @override
  void dispose() {
    clear?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final p = point;
        int pixel(double x, double extent, double count) =>
            (x / extent * count).floor().clamp(0, count.toInt() - 1);
        return MouseRegion(
          opaque: false,
          onExit: (_) {
            if (active == null) reset();
          },
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerHover: pointer
                ? (e) {
                    if (active != null || trail.isNotEmpty) return;
                    setState(() => point = e.localPosition);
                  }
                : null,
            onPointerDown: (e) {
              if (e.buttons != kPrimaryButton || active != null) return;
              clear?.cancel();
              setState(() {
                active = e.pointer;
                point = e.localPosition;
                trail
                  ..clear()
                  ..add(e.localPosition);
              });
            },
            onPointerMove: (e) {
              if (active != e.pointer) return;
              setState(() {
                point = e.localPosition;
                if (pointer) {
                  if (trail.length >= 128) trail.removeAt(0);
                  trail.add(e.localPosition);
                }
              });
            },
            onPointerCancel: (e) {
              if (active == e.pointer) reset();
            },
            onPointerUp: (e) {
              if (active != e.pointer) return;
              active = null;
              clear = Timer(const Duration(milliseconds: 280), reset);
            },
            child: IgnorePointer(
              child: RepaintBoundary(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (p != null)
                      CustomPaint(
                        painter: _PointerPainter(
                          p,
                          trail,
                          pointer,
                          MirrorGuide.touches.enabled(widget.mask) &&
                              trail.isNotEmpty,
                          colors.primary,
                        ),
                      ),
                    if (p != null && pointer)
                      Align(
                        alignment: Alignment.topLeft,
                        child: ColoredBox(
                          color: colors.surface,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Text(
                              'X ${pixel(p.dx, size.width, widget.pixels.width)}   Y ${pixel(p.dy, size.height, widget.pixels.height)}',
                              style: TextStyle(
                                color: colors.onSurface,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 轨迹与触点独立于视频重绘。
class _PointerPainter extends CustomPainter {
  _PointerPainter(this.point, this.trail, this.pointer, this.touch, this.color);
  final Offset point;
  final List<Offset> trail;
  final bool pointer, touch;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final paint = Paint()
      ..color = color.withValues(alpha: 0.55)
      ..strokeWidth = 1;
    if (pointer) {
      canvas.drawLine(Offset(0, point.dy), Offset(size.width, point.dy), paint);
      canvas.drawLine(
        Offset(point.dx, 0),
        Offset(point.dx, size.height),
        paint,
      );
      if (trail.length > 1) {
        canvas.drawPath(
          Path()..addPolygon(trail, false),
          paint
            ..color = color.withValues(alpha: 0.65)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
      }
    }
    if (touch) {
      const radius = 10.0;
      canvas.drawCircle(
        point,
        radius,
        paint
          ..style = PaintingStyle.fill
          ..color = color.withValues(alpha: 0.28),
      );
      canvas.drawCircle(
        point,
        radius,
        paint
          ..style = PaintingStyle.stroke
          ..color = color.withValues(alpha: 0.6)
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(_PointerPainter oldDelegate) => true;
}

/// 归一化矩形随视频缩放，无需再次拉取设备树。
class _BoundsPainter extends CustomPainter {
  _BoundsPainter(this.rects, this.color);
  final List<Rect> rects;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..color = color
      ..strokeWidth = 1;
    for (final r in rects) {
      canvas.drawRect(
        Rect.fromLTRB(
          r.left * size.width,
          r.top * size.height,
          r.right * size.width,
          r.bottom * size.height,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_BoundsPainter oldDelegate) =>
      rects != oldDelegate.rects || color != oldDelegate.color;
}
