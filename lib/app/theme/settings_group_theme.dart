import 'package:material_ui/material_ui.dart';

import 'app_theme_colors.dart';

/// 设置页分组卡片与设置行的现有配色和字号，各分类共用同一套明暗外观。
extension SettingsGroupTheme on ThemeData {
  bool get _darkSettings => brightness == Brightness.dark;

  TextStyle get settingsGroupTitle => TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w600,
    color: _darkSettings ? Colors.white60 : const Color(0xFF64748B),
  );

  TextStyle get settingsRowTitle => TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w600,
    color: _darkSettings ? Colors.white : const Color(0xFF1E293B),
  );

  TextStyle get settingsRowSubtitle => TextStyle(
    fontSize: 12.5,
    color: _darkSettings ? Colors.white54 : const Color(0xFF94A3B8),
  );

  Color get settingsRowDivider => _darkSettings
      ? Colors.white.withValues(alpha: 0.06)
      : const Color(0xFFF1F5F9);

  BoxDecoration get settingsCardDecoration => BoxDecoration(
    color: _darkSettings
        ? appColors.panelSurface.withValues(alpha: 0.6)
        : appColors.panelSurface,
    borderRadius: BorderRadius.circular(16),
    border: Border.all(
      color: _darkSettings
          ? Colors.white.withValues(alpha: 0.08)
          : appColors.subtleBorder,
    ),
    boxShadow: _darkSettings
        ? null
        : [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.02),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
  );
}
