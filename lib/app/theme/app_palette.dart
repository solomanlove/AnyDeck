import 'package:material_ui/material_ui.dart';

/// 与明暗主题无关的品牌基础色；业务 UI 优先通过 [ColorScheme] 获取语义颜色。
abstract final class AppPalette {
  static const Color primary = Color(0xff09c47c);

  /// 与 macOS 主窗口按钮对应的固定功能色。
  static const Color windowClose = Color(0xffff5f57);
  static const Color windowMinimize = Color(0xffffbd2e);
  static const Color windowMaximize = Color(0xff28c840);

  /// 设备品牌封面与 Logo 共用白底，文字在明暗主题下均保持可读。
  static const Color deviceBrandCoverBackground = Colors.white;
  static const Color deviceBrandCoverForeground = Color(0xff616161);
}
