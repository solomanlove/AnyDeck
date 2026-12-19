import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';
import '../model/desktop_chrome_policy.dart';

/// 工作区公共背景。[child] 为页面内容；[border] 用于导航与内容分隔。
/// Windows 与 macOS 在同一底色上叠加相同颜色，仅 macOS 对下层做模糊。
class DesktopWorkspaceSurface extends StatelessWidget {
  const DesktopWorkspaceSurface({super.key, required this.child, this.border});

  final Widget child;
  final Border? border;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final chrome = DesktopChromePolicy.current;
    final content = DecoratedBox(
      decoration: BoxDecoration(
        color: chrome.usesMacChrome || chrome.usesCustomCaption
            ? theme.appColors.glassSurface
            : theme.colorScheme.surface,
        border: border,
      ),
      // Material 必须位于装饰层上方，保证列表底色与 Ink 可见。
      child: Material(type: MaterialType.transparency, child: child),
    );
    if (!chrome.usesMacChrome) return content;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: content,
      ),
    );
  }
}
