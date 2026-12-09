// 主窗口标题区的侧栏切换按钮。
import 'package:flutter/material.dart';

import '../../../app/l10n/app_localizations.dart';

/// 放在窗口控制按钮右侧。传入当前显隐状态 [visible] 和切换回调 [onPressed]。
class DashboardSidebarToggleButton extends StatelessWidget {
  const DashboardSidebarToggleButton({
    super.key,
    required this.visible,
    required this.onPressed,
  });

  final bool visible;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return IconButton(
      tooltip: context.l10n.t(visible ? 'hideSidebar' : 'showSidebar'),
      onPressed: onPressed,
      style: IconButton.styleFrom(
        fixedSize: const Size.square(28),
        minimumSize: Size.zero,
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        hoverColor: color.withValues(alpha: 0.08),
        highlightColor: color.withValues(alpha: 0.16),
      ),
      icon: CustomPaint(
        size: const Size.square(18),
        painter: _SidebarPainter(color, visible),
      ),
    );
  }
}

class _SidebarPainter extends CustomPainter {
  const _SidebarPainter(this.color, this.visible);

  final Color color;
  final bool visible;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = RRect.fromLTRBR(1, 2.5, 17, 15.5, const Radius.circular(2.5));
    if (visible) {
      canvas.save();
      canvas.clipRRect(frame);
      canvas.drawRect(
        const Rect.fromLTRB(1, 2.5, 6.5, 15.5),
        Paint()..color = color.withValues(alpha: 0.24),
      );
      canvas.restore();
    }
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    canvas.drawRRect(frame, stroke);
    canvas.drawLine(const Offset(6.5, 2.5), const Offset(6.5, 15.5), stroke);
  }

  @override
  bool shouldRepaint(_SidebarPainter oldDelegate) =>
      color != oldDelegate.color || visible != oldDelegate.visible;
}
