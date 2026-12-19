import 'package:flutter/foundation.dart';
import 'package:window_manager/window_manager.dart';

/// 集中描述宿主系统的窗口装饰策略，与连接设备的 Android/iOS 平台无关。
class DesktopChromePolicy {
  const DesktopChromePolicy(this.platform);

  final TargetPlatform platform;

  static DesktopChromePolicy get current =>
      DesktopChromePolicy(defaultTargetPlatform);

  bool get usesMacChrome => !kIsWeb && platform == TargetPlatform.macOS;
  bool get usesCustomCaption => !kIsWeb && platform == TargetPlatform.windows;

  /// Linux 主窗口在 Flutter 内绘制三色按钮，与 macOS 共用导航和标题区。
  bool get usesLinuxControls => !kIsWeb && platform == TargetPlatform.linux;
  bool get usesIntegratedMainBar => usesMacChrome || usesLinuxControls;

  TitleBarStyle get mainTitleBarStyle => usesIntegratedMainBar || usesCustomCaption
      ? TitleBarStyle.hidden
      : TitleBarStyle.normal;

  /// 子窗口保留系统控制，避免改变投屏客户区内的工具栏与坐标关系。
  TitleBarStyle get subWindowTitleBarStyle =>
      usesMacChrome ? TitleBarStyle.hidden : TitleBarStyle.normal;

  /// Windows 的导航位于自绘标题栏下方，保留独立的折叠按钮空间。
  bool get supportsSidebarToggle => usesIntegratedMainBar || usesCustomCaption;
  double get sidebarTopInset => supportsSidebarToggle ? 36 : 14;
  double get mainToolbarLeadingInset => usesIntegratedMainBar ? 80 : 0;

  /// 独立子窗口只在 macOS 上避让原生按钮。
  double get toolbarLeadingInset => usesMacChrome ? 80 : 0;
}
