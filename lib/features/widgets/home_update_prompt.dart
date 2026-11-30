import 'package:flutter/widgets.dart';

import '../../core/update/app_update_controller.dart';

/// 首页可见后静默检查新版；若用户正在其他页面或弹窗，等待返回首页再提示。
/// [active] 表示首页在主窗口中被选中，[showUpdate] 展示已有查询结果。
class HomeUpdatePrompt extends StatefulWidget {
  const HomeUpdatePrompt({
    super.key,
    required this.active,
    required this.automaticUpdates,
    required this.canPresent,
    required this.controller,
    required this.showUpdate,
    required this.child,
  });

  final bool active;

  /// 设置加载完成且用户启用自动更新时才允许首页访问网络。
  final bool automaticUpdates;

  /// 启动依赖提示处理完成后允许弹窗，元数据查询可提前执行。
  final bool canPresent;
  final AppUpdateController controller;
  final Future<void> Function() showUpdate;
  final Widget child;

  @override
  State<HomeUpdatePrompt> createState() => _HomeUpdatePromptState();
}

class _HomeUpdatePromptState extends State<HomeUpdatePrompt> {
  bool _current = false;
  bool _scheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _current = ModalRoute.isCurrentOf(context) ?? true;
    _schedule();
  }

  @override
  void didUpdateWidget(HomeUpdatePrompt old) {
    super.didUpdateWidget(old);
    if (widget.active != old.active ||
        widget.automaticUpdates != old.automaticUpdates ||
        widget.canPresent != old.canPresent ||
        widget.controller != old.controller) {
      _schedule();
    }
  }

  void _schedule() {
    if (_scheduled || !_current || !widget.active || !widget.automaticUpdates) {
      return;
    }
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _scheduled = false;
      if (!mounted || !widget.active || !_current) return;
      final controller = widget.controller;
      await controller.checkOnHome(
        enabled: () => mounted && widget.automaticUpdates,
      );
      if (!mounted ||
          !widget.active ||
          !widget.canPresent ||
          !widget.automaticUpdates ||
          controller != widget.controller ||
          ModalRoute.of(context)?.isCurrent == false) {
        return;
      }
      if (controller.takeHomePrompt()) await widget.showUpdate();
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
