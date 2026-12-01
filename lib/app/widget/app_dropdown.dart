import 'package:dropdown_button2/dropdown_button2.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme_sizes.dart';

/// 选项占满菜单宽度，首尾的 Hover 和按压由同一层外框裁切。
DropdownStyleData _menuStyle(BorderRadius radius, Color? background) =>
    DropdownStyleData(
      padding: EdgeInsets.zero,
      decoration: BoxDecoration(borderRadius: radius, color: background),
    );

/// 带描边的下拉按钮表面。将选择器放入 [child]，用 [color] 和 [borderColor] 设置底色与边框。
/// 外框直接承载并裁切水波纹，图文留白应通过选择器的 buttonPadding 设置。
class AppDropdownSurface extends StatelessWidget {
  const AppDropdownSurface({
    super.key,
    required this.child,
    this.color,
    this.borderColor,
  });

  final Widget child;
  final Color? color;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) => Material(
    color: color ?? Colors.transparent,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: AppThemeSizes.radiusMedium,
      side: BorderSide(
        color:
            borderColor ??
            Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5),
      ),
    ),
    child: DropdownButtonHideUnderline(child: child),
  );
}

/// 普通下拉选择器。用 [items] 提供选项，[value] 与 [onChanged] 绑定当前值。
/// [isExpanded] 控制按钮宽度，[icon] 和 [style] 沿用所在工具栏的样式，
/// [buttonPadding] 在按钮点击区域内部留白，[dropdownColor] 和 [borderRadius] 只设置弹出菜单。
class AppDropdownButton<T> extends DropdownButton2<T> {
  AppDropdownButton({
    super.key,
    required super.items,
    required super.value,
    required super.onChanged,
    super.isExpanded,
    super.style,
    Widget icon = const Icon(Icons.arrow_drop_down),
    EdgeInsetsGeometry? buttonPadding,
    Color? dropdownColor,
    BorderRadius borderRadius = AppThemeSizes.radiusLarge,
  }) : super(
         buttonStyleData: ButtonStyleData(padding: buttonPadding),
         iconStyleData: IconStyleData(icon: icon),
         dropdownStyleData: _menuStyle(borderRadius, dropdownColor),
       );
}

/// 表单下拉选择器。用 [initialValue] 初始化字段，[items] 可含禁用项或空值项。
/// [onChanged] 接收选中的值，[hint] 与 [decoration] 提供占位文案和表单外观。
/// [isDense]、[isExpanded]、[icon] 和 [style] 控制按钮，[borderRadius] 控制菜单。
class AppDropdownFormField<T> extends DropdownButtonFormField2<T> {
  AppDropdownFormField({
    super.key,
    required super.items,
    required T? initialValue,
    required super.onChanged,
    super.hint,
    super.decoration,
    super.isDense,
    super.isExpanded,
    super.style,
    Widget icon = const Icon(Icons.arrow_drop_down),
    BorderRadius borderRadius = AppThemeSizes.radiusLarge,
  }) : super(
         value: initialValue,
         iconStyleData: IconStyleData(icon: icon),
         dropdownStyleData: _menuStyle(borderRadius, null),
       );
}
