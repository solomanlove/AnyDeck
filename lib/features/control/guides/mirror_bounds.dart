import 'dart:async';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/device_info/device_display_frame.dart';
import '../../../core/ios/ios_layout_service.dart';
import '../../../core/ios/ios_mirror_service.dart';
import '../../../core/layout_inspector/layout_node.dart';
import '../../../core/providers/app_providers.dart';

/// 同一设备、方向和画面大小共享一次抓取，最后一个窗口解除订阅后停止。
typedef GuideSource = ({String id, Size pixels, bool ios, bool harmony});

/// 串行读取，避免设备响应较慢时堆积命令。只保留矩形，不缓存界面文本。
final mirrorBoundsProvider = StreamProvider.autoDispose
    .family<List<Rect>?, GuideSource>((ref, source) async* {
      var stopped = false;
      final done = Completer<void>();
      ref.onDispose(() {
        stopped = true;
        done.complete();
      });
      final id = source.id;
      final pixels = source.pixels;
      while (!stopped) {
        try {
          var screen = pixels;
          final LayoutNode root;
          if (source.ios) {
            root =
                (await IosLayoutService(ref.read(iosCommandServiceProvider))
                        .capture(
                          id,
                          imageWidth: pixels.width.round(),
                          imageHeight: pixels.height.round(),
                        ))
                    .$1;
          } else {
            final service = ref.read(layoutInspectorServiceProvider);
            if (!source.harmony) {
              final frame = await DeviceDisplayFrame.read(
                ref.read(adbServiceProvider),
                id,
              );
              if (stopped) return;
              if (frame != null) {
                screen = Size(frame.width.toDouble(), frame.height.toDouble());
              }
            }
            root = await service.captureMirrorBounds(
              id,
              harmony: source.harmony,
            );
          }
          if (stopped) return;
          final rects = normalizedBounds(root, screen);
          yield rects.isEmpty ? null : rects;
        } catch (_) {
          if (stopped) return;
          yield null;
        }
        await done.future.timeout(const Duration(seconds: 4), onTimeout: () {});
      }
    });

/// 以屏幕原点裁剪、去重，避免弹窗根节点被拉伸到全屏。
List<Rect> normalizedBounds(LayoutNode root, Size screen) {
  if (screen.isEmpty) return [];
  final pending = [root];
  final rects = <Rect>{};
  final frame = Offset.zero & screen;
  while (pending.isNotEmpty && rects.length < 1500) {
    final node = pending.removeLast();
    pending.addAll(node.children);
    final rect = node.rect?.intersect(frame);
    if (rect == null || rect.isEmpty || rect == frame) continue;
    rects.add(
      Rect.fromLTRB(
        rect.left / screen.width,
        rect.top / screen.height,
        rect.right / screen.width,
        rect.bottom / screen.height,
      ),
    );
  }
  return rects.toList();
}
