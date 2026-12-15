import 'package:material_ui/material_ui.dart';

/// 设备行或卡片内的独立提示，用于多个 Tooltip 共用一个可点击父级的场景。
///
/// [message] 是悬停时的完整说明，[child] 是图标或标签。
/// 例如 `DeviceItemTooltip(message: tag, child: Text(tag))`。
/// 仅当父级已汇总朗读完整说明时，才将 [describedByParent] 设为 true。
class DeviceItemTooltip extends StatelessWidget {
  const DeviceItemTooltip({
    super.key,
    required this.message,
    required this.child,
    this.describedByParent = false,
  });

  final String message;
  final Widget child;
  final bool describedByParent;

  @override
  Widget build(BuildContext context) {
    // 每个 OverlayPortal 需要独立的语义父节点。只排除重复的内容，
    // 排除整个 Tooltip 或与相邻提示合并都会使浮层脱离 AXTree。
    return Semantics(
      container: true,
      child: Tooltip(
        message: message,
        excludeFromSemantics: describedByParent,
        child: describedByParent ? ExcludeSemantics(child: child) : child,
      ),
    );
  }
}
