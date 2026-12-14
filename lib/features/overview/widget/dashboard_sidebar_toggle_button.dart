// 主窗口标题区的侧栏切换按钮。
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';

/// 放在窗口控制按钮右侧。传入当前显隐状态 [visible] 和切换回调 [onPressed]。
class DashboardSidebarToggleButton extends StatelessWidget {
  const DashboardSidebarToggleButton({
    super.key,
    required this.visible,
    required this.onPressed,
  });

  /// 与标题栏共用的按钮点击区域边长。
  static const double extent = 28;

  final bool visible;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return IconButton(
      tooltip: context.l10n.t(visible ? 'hideSidebar' : 'showSidebar'),
      onPressed: onPressed,
      style: IconButton.styleFrom(
        fixedSize: const Size.square(extent),
        minimumSize: Size.zero,
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        hoverColor: color.withValues(alpha: 0.09),
        highlightColor: color.withValues(alpha: 0.15),
        splashFactory: NoSplash.splashFactory,
      ),
      icon: TweenAnimationBuilder<double>(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
        tween: Tween(end: visible ? 1.0 : 0.0),
        builder: (context, openness, _) => CustomPaint(
          size: const Size.square(20),
          painter: _SidebarPainter(color, openness),
        ),
      ),
    );
  }
}

class _SidebarPainter extends CustomPainter {
  const _SidebarPainter(this.color, this.openness);

  final Color color;
  final double openness;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = RRect.fromLTRBR(1, 3, 19, 17, const Radius.circular(3.25));
    final divider = 5.5 + 2.5 * openness;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawRRect(frame, stroke);
    canvas.drawLine(Offset(divider, 3), Offset(divider, 17), stroke);

    // 收起时分隔线向左滑动，导航短线同步淡出。
    stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.15
      ..color = color.withValues(alpha: openness);
    for (final top in const [7.0, 10.0, 13.0]) {
      canvas.drawLine(Offset(3.5, top), Offset(divider - 2.5, top), stroke);
    }
  }

  @override
  bool shouldRepaint(_SidebarPainter oldDelegate) =>
      color != oldDelegate.color || openness != oldDelegate.openness;
}
