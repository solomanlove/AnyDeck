// Linux 主窗口沿用 macOS 的标题区几何，操作仍由宿主窗口管理器执行。
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/app_palette.dart';
import '../controller/desktop_caption_controller.dart';

/// 放在 MaterialApp.builder 中，将主窗口路由 [child] 放在窗口控件下层。
/// 按钮只占用左上角预留区域，保持页面原有尺寸与拖窗区域。
class LinuxWindowFrame extends StatefulWidget {
  const LinuxWindowFrame({super.key, required this.child});

  final Widget child;

  @override
  State<LinuxWindowFrame> createState() => _LinuxWindowFrameState();
}

class _LinuxWindowFrameState extends State<LinuxWindowFrame> {
  final _controller = DesktopCaptionController();
  bool _hovered = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // 主窗口 builder 在 Navigator 外，提供整窗 Overlay 以免裁剪按钮提示。
    return Overlay.wrap(
      child: ListenableBuilder(
        listenable: _controller,
        child: widget.child,
        builder: (context, child) {
          // 保持路由树位置稳定，最大化和全屏时关闭边缘缩放热区。
          return DragToResizeArea(
            resizeEdgeSize: _controller.maximized || _controller.fullScreen
                ? 0
                : 4,
            child: Stack(
              fit: StackFit.expand,
              children: [
                child!,
                if (!_controller.fullScreen)
                  Positioned(
                    top: 4,
                    left: 4,
                    width: 72,
                    height: 24,
                    child: Material(
                      type: MaterialType.transparency,
                      child: MouseRegion(
                        onEnter: (_) => setState(() => _hovered = true),
                        onExit: (_) => setState(() => _hovered = false),
                        child: Row(
                          children: [
                            _button(
                              l10n.t('close'),
                              AppPalette.windowClose,
                              Icons.close,
                              _controller.close,
                            ),
                            _button(
                              l10n.t('windowMinimize'),
                              AppPalette.windowMinimize,
                              Icons.remove,
                              _controller.minimize,
                            ),
                            _button(
                              l10n.t(
                                _controller.maximized
                                    ? 'windowRestore'
                                    : 'windowMaximize',
                              ),
                              AppPalette.windowMaximize,
                              _controller.maximized
                                  ? Icons.fullscreen_exit
                                  : Icons.fullscreen,
                              _controller.toggleMaximized,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  // 点击区比圆点更大，鼠标移入按钮组时同时展示三个操作图标。
  Widget _button(
    String label,
    Color color,
    IconData icon,
    VoidCallback action,
  ) {
    return IconButton(
      tooltip: label,
      onPressed: _controller.busy ? null : action,
      style: IconButton.styleFrom(
        fixedSize: const Size.square(24),
        minimumSize: Size.zero,
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: DecoratedBox(
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        child: SizedBox.square(
          dimension: 14,
          child: _hovered ? Icon(icon, size: 12, color: Colors.black87) : null,
        ),
      ),
    );
  }
}
