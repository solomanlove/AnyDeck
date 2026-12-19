import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';
import '../model/desktop_chrome_policy.dart';

/// 工作区公共背景。[child] 为页面内容；[border] 用于导航与内容分隔。
/// macOS 和 Linux 共用通透材质，Windows 使用主题实色。
class DesktopWorkspaceSurface extends StatelessWidget {
  const DesktopWorkspaceSurface({super.key, required this.child, this.border});

  final Widget child;
  final Border? border;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DesktopChromePolicy.current.usesIntegratedMainBar;
    final content = DecoratedBox(
      decoration: BoxDecoration(
        color: glass
            ? theme.appColors.glassSurface
            : theme.colorScheme.surface,
        border: border,
      ),
      // Material 必须位于装饰层上方，保证列表底色与 Ink 可见。
      child: Material(type: MaterialType.transparency, child: child),
    );
    if (!glass) return content;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: content,
      ),
    );
  }
}
