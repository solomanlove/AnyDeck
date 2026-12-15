import 'package:material_ui/material_ui.dart';

/// 全局 UI 尺寸规范，仅保存与明暗主题无关的布局、边框和圆角尺寸。
abstract final class AppThemeSizes {
  /// 开关只缩放绘制尺寸，保留原有布局和点击区域。
  static const double switchScale = 0.75;

  static const double borderWidth = 1;
  static const double strongBorderWidth = 1.5;

  /// 主侧栏收起和展开时，导航图标使用相同的边长。
  static const double navigationIconSize = 24;

  /// 展开侧栏的导航行高度，也是收起侧栏后底部工具和「更多功能」的按钮边长。
  static const double navigationItemHeight = 44;

  static const BorderRadius radiusSmall = BorderRadius.all(Radius.circular(4));
  static const BorderRadius radiusMedium = BorderRadius.all(Radius.circular(8));
  static const BorderRadius radiusLarge = BorderRadius.all(Radius.circular(12));

  /// 主侧栏、设置分类与搜索框共用的圆角。
  static const BorderRadius radiusNavigation = BorderRadius.all(
    Radius.circular(10),
  );

  /// 设备与模拟器搜索框共用内边距，放大文字时允许自然增高。
  static const EdgeInsets searchFieldContentPadding = EdgeInsets.symmetric(
    horizontal: 12,
    vertical: 10,
  );

  /// 搜索与清除图标的最小区域，避免默认 48px 高度撑高搜索框。
  static const BoxConstraints searchFieldIconConstraints = BoxConstraints(
    minWidth: 40,
    minHeight: 40,
  );

  /// Android 和 iOS 模拟器表头与数据行共用的水平内边距。
  static const emulatorTablePadding = EdgeInsets.symmetric(horizontal: 28);
}
