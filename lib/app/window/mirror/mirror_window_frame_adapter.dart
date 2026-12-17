import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../multi_window_compat.dart';

/// 处理独立投屏窗口的原生 frame 读取和宽高比适配。
class MirrorWindowFrameAdapter {
  const MirrorWindowFrameAdapter._();

  static Future<Rect?> getWindowFrame(MethodChannel windowChannel) async {
    if (Platform.isMacOS) {
      try {
        final res = await windowChannel.invokeMethod('getWindowFrame');
        if (res is Map) {
          final left = (res['left'] as num).toDouble();
          final top = (res['top'] as num).toDouble();
          final width = (res['width'] as num).toDouble();
          final height = (res['height'] as num).toDouble();
          return Rect.fromLTWH(left, top, width, height);
        }
      } on MissingPluginException {
        return _getWindowManagerBounds();
      } catch (e) {
        debugPrint('Failed to get window frame on macOS: $e');
      }
      return null;
    }
    return _getWindowManagerBounds();
  }

  /// 计算贴合指定比例后的新窗口 Frame。
  /// 当横竖屏方向发生翻转时，以原窗口中心点为锚点旋转并重设宽高。
  static Rect? calculateFittedFrame({
    required Rect frame,
    required double aspectRatio,
    required double viewerW,
    required double viewerH,
    bool preserveViewerLongSide = false,
    Size minimumWindowSize = Size.zero,
  }) {
    if (!_isValid(aspectRatio) || !_isValid(viewerW) || !_isValid(viewerH)) {
      return null;
    }
    if (!_isValid(frame.width) || !_isValid(frame.height)) {
      return null;
    }

    final containerRatio = viewerW / viewerH;
    if (!_isValid(containerRatio)) return null;

    final centerX = frame.left + frame.width / 2;
    final centerY = frame.top + frame.height / 2;
    var chromeWidth = frame.width - viewerW;
    if (chromeWidth < 0 || chromeWidth > 120) {
      chromeWidth = mirrorWindowSideChromeWidth;
    }

    final isOldPortrait = containerRatio < 1.0;
    final isNewLandscape = aspectRatio > 1.0;
    final isOldLandscape = containerRatio > 1.0;
    final isNewPortrait = aspectRatio < 1.0;
    final isOrientationSwapped =
        (isOldPortrait && isNewLandscape) || (isOldLandscape && isNewPortrait);

    double newWindowW;
    double newWindowH;

    if (isOrientationSwapped) {
      var chromeHeight = frame.height - viewerH;
      if (chromeHeight < 20 || chromeHeight > 120) {
        chromeHeight = 30.0;
      }

      if (isOldPortrait && isNewLandscape) {
        // 竖屏转横屏：横屏内容基准宽度取原竖屏内容高度 viewerH
        final targetViewerW = viewerH;
        final targetViewerH = targetViewerW / aspectRatio;
        newWindowW = targetViewerW + chromeWidth;
        newWindowH = targetViewerH + chromeHeight;
      } else {
        // 横屏转竖屏：竖屏内容基准高度取原横屏内容宽度 viewerW
        final targetViewerH = viewerW;
        final targetViewerW = targetViewerH * aspectRatio;
        newWindowW = targetViewerW + chromeWidth;
        newWindowH = targetViewerH + chromeHeight;
      }
    } else {
      // 同方向常规比例微调
      var deltaW = 0.0;
      var deltaH = 0.0;
      if (preserveViewerLongSide) {
        // 内外屏往返时固定画面长边，避免每次都缩短另一边。工具栏不参与缩放。
        final longSide = viewerW > viewerH ? viewerW : viewerH;
        deltaW = (aspectRatio > 1 ? longSide : longSide * aspectRatio) - viewerW;
        deltaH = (aspectRatio > 1 ? longSide / aspectRatio : longSide) - viewerH;
      } else if (containerRatio > aspectRatio) {
        deltaW = viewerH * aspectRatio - viewerW;
      } else if (containerRatio < aspectRatio) {
        deltaH = viewerW / aspectRatio - viewerH;
      }

      if (deltaW.abs() < 4 && deltaH.abs() < 4) return null;
      newWindowW = frame.width + deltaW;
      newWindowH = frame.height + deltaH;
    }

    // 原生最小尺寸会单独限制宽或高，需按画面比例同步补足另一边。
    if (newWindowW < minimumWindowSize.width) {
      newWindowW = minimumWindowSize.width;
      newWindowH = (newWindowW - chromeWidth) / aspectRatio +
          mirrorWindowTopChromeHeight;
    }
    if (newWindowH < minimumWindowSize.height) {
      newWindowH = minimumWindowSize.height;
      newWindowW = (newWindowH - mirrorWindowTopChromeHeight) * aspectRatio +
          chromeWidth;
    }
    var newLeft = centerX - newWindowW / 2;
    var newTop = centerY - newWindowH / 2;
    if (newWindowW < 200 || newWindowH < 200) return null;
    if (!_isValid(newWindowW) || !_isValid(newWindowH)) return null;
    // 屏幕坐标可为零或负数，先校验有限值，再执行既有边界收敛。
    if (!newLeft.isFinite || !newTop.isFinite) return null;

    if (newLeft < 0) newLeft = 0;
    if (newTop < 0) newTop = 0;

    return Rect.fromLTWH(newLeft, newTop, newWindowW, newWindowH);
  }

  static Future<void> fitWindowToAspectRatio({
    required MethodChannel windowChannel,
    required double aspectRatio,
    required double viewerW,
    required double viewerH,
    bool preserveViewerLongSide = false,
    bool animateOrientationChange = false,
    Size minimumWindowSize = Size.zero,
  }) async {
    final frame = await getWindowFrame(windowChannel);
    if (frame == null) return;

    final newFrame = calculateFittedFrame(
      frame: frame,
      aspectRatio: aspectRatio,
      viewerW: viewerW,
      viewerH: viewerH,
      preserveViewerLongSide: preserveViewerLongSide,
      minimumWindowSize: minimumWindowSize,
    );
    if (newFrame == null) return;

    // 横竖屏翻转直接插值到目标窗口 frame，不额外创建正方形过渡阶段。
    if (animateOrientationChange &&
        Platform.isMacOS &&
        (viewerW < viewerH) != (aspectRatio < 1)) {
      try {
        await windowChannel.invokeMethod('animateWindowFrame', _frameArgs(newFrame));
        return;
      } on MissingPluginException {
        // 旧版窗口桥接不支持动画时，继续使用直接贴合。
      } catch (e) {
        debugPrint('Failed to animate window frame on macOS: $e');
      }
    }

    final newLeft = newFrame.left;
    final newTop = newFrame.top;
    final newWindowW = newFrame.width;
    final newWindowH = newFrame.height;

    if (Platform.isMacOS) {
      try {
        await windowChannel.invokeMethod('setWindowFrame', _frameArgs(newFrame));
        return;
      } on MissingPluginException {
        // 脚本直启投屏窗口时没有 desktop_multi_window 子窗口原生 channel。
      } catch (e) {
        debugPrint('Failed to set window frame on macOS: $e');
        return;
      }
      await _setWindowManagerBounds(
        Rect.fromLTWH(newLeft, newTop, newWindowW, newWindowH),
      );
    } else {
      await _setWindowManagerBounds(
        Rect.fromLTWH(newLeft, newTop, newWindowW, newWindowH),
      );
    }
  }

  static bool _isValid(double value) {
    return value > 0 && !value.isNaN && !value.isInfinite;
  }

  static Map<String, double> _frameArgs(Rect frame) => {
    'left': frame.left,
    'top': frame.top,
    'width': frame.width,
    'height': frame.height,
  };

  static Future<Rect?> _getWindowManagerBounds() async {
    try {
      return await windowManager.getBounds();
    } catch (e) {
      debugPrint('Failed to get window bounds via windowManager: $e');
      return null;
    }
  }

  static Future<void> _setWindowManagerBounds(Rect bounds) async {
    try {
      await windowManager.setBounds(bounds);
    } catch (e) {
      debugPrint('Failed to set window frame: $e');
    }
  }
}
