import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'app_theme_color.dart';
import 'app_theme_colors.dart';
import 'app_theme_sizes.dart';

export 'app_palette.dart';
export 'app_theme_color.dart';
export 'app_theme_colors.dart';
export 'app_theme_sizes.dart';
export 'device_workspace_theme.dart';

/// 根据用户选择的主色构建 Material 3 的浅色和深色主题。
ThemeData buildAppTheme(
  Brightness brightness, {
  AppThemeColor themeColor = AppThemeColor.green,
}) {
  final seed = themeColor.color;
  final isDark = brightness == Brightness.dark;
  final appColors = isDark ? AppThemeColors.dark : AppThemeColors.light;
  final colorScheme =
      ColorScheme.fromSeed(seedColor: seed, brightness: brightness).copyWith(
        primary: seed,
        onPrimary: Colors.white,
        outline: isDark
            ? AppThemeColors.dark.strongBorder
            : AppThemeColors.light.strongBorder,
        outlineVariant: isDark
            ? AppThemeColors.dark.subtleBorder
            : AppThemeColors.light.subtleBorder,
      );

  return ThemeData(
    useMaterial3: true,
    // 两端均优先使用系统无衬线中文字体。
    fontFamilyFallback: switch (defaultTargetPlatform) {
      TargetPlatform.linux => const ['Noto Sans', 'Noto Sans CJK SC', 'Source Han Sans SC'],
      TargetPlatform.windows => const ['Microsoft YaHei UI', 'Microsoft YaHei'],
      _ => null,
    },
    colorScheme: colorScheme,
    // Apple 自适应开关默认沿用系统绿色，统一应用用户选择的主色。
    cupertinoOverrideTheme: CupertinoThemeData(
      primaryColor: colorScheme.primary,
      applyThemeToAll: true,
    ),
    extensions: <ThemeExtension<dynamic>>[appColors],
    scaffoldBackgroundColor: isDark
        ? const Color(0xff0f172a)
        : const Color(0xfff7f8fb),
    canvasColor: appColors.panelSurface,
    visualDensity: VisualDensity.standard,
    dialogTheme: DialogThemeData(
      backgroundColor: appColors.panelSurface,
      surfaceTintColor: Colors.transparent,
    ),
    appBarTheme: AppBarTheme(
      centerTitle: false,
      elevation: 0,
      backgroundColor: isDark
          ? const Color(0xff0f172a)
          : const Color(0xfff7f8fb),
      foregroundColor: isDark
          ? const Color(0xffe2e8f0)
          : const Color(0xff172033),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: isDark ? const Color(0xff111827) : Colors.white,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: AppThemeSizes.radiusMedium,
        side: BorderSide(
          color: isDark
              ? AppThemeColors.dark.subtleBorder
              : AppThemeColors.light.subtleBorder,
        ),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: isDark
          ? AppThemeColors.dark.subtleBorder
          : AppThemeColors.light.subtleBorder,
      thickness: AppThemeSizes.borderWidth,
      space: AppThemeSizes.borderWidth,
    ),
    iconTheme: IconThemeData(
      color: isDark
          ? AppThemeColors.dark.toolbarForeground
          : AppThemeColors.light.toolbarForeground,
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: const OutlineInputBorder(
        borderRadius: AppThemeSizes.radiusMedium,
      ),
      isDense: true,
    ),
    // ChoiceChip 单独读取 secondary 配置，统一预设与筛选的选中配色。
    chipTheme: ChipThemeData(
      secondarySelectedColor: colorScheme.primaryContainer,
      secondaryLabelStyle: TextStyle(color: colorScheme.onPrimaryContainer),
      checkmarkColor: colorScheme.onPrimaryContainer,
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: AppThemeSizes.radiusSmall),
      checkColor: WidgetStateProperty.all(Colors.white),
      fillColor: WidgetStateProperty.resolveWith<Color?>((states) {
        if (states.contains(WidgetState.selected)) {
          return colorScheme.primary;
        }
        return Colors.transparent;
      }),
      side: WidgetStateBorderSide.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return BorderSide(color: colorScheme.primary, width: 1.5);
        }
        return BorderSide(
          color: isDark ? const Color(0xff475569) : const Color(0xffcbd5e1),
          width: AppThemeSizes.strongBorderWidth,
        );
      }),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith<Color?>((states) {
        if (states.contains(WidgetState.selected)) {
          return colorScheme.primary;
        }
        return isDark ? const Color(0xff475569) : const Color(0xffcbd5e1);
      }),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        foregroundColor: isDark ? Colors.white : const Color(0xff1f2937),
        backgroundColor: appColors.panelSurface,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        shape: RoundedRectangleBorder(
          borderRadius: AppThemeSizes.radiusMedium,
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        foregroundColor: Colors.white,
        backgroundColor: colorScheme.primary,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        shape: const RoundedRectangleBorder(
          borderRadius: AppThemeSizes.radiusMedium,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: colorScheme.primary,
        side: BorderSide(color: colorScheme.primary),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        shape: const RoundedRectangleBorder(
          borderRadius: AppThemeSizes.radiusMedium,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: colorScheme.primary,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        shape: const RoundedRectangleBorder(
          borderRadius: AppThemeSizes.radiusMedium,
        ),
      ),
    ),
  );
}
