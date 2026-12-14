import 'package:dropdown_button2/dropdown_button2.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme_sizes.dart';

const _itemPadding = EdgeInsets.symmetric(horizontal: 16);
const _itemStyle = MenuItemStyleData(padding: EdgeInsets.zero);

/// 普通按钮和表单共用的菜单项。用 [value] 绑定选项值，[child] 展示内容，
/// [enabled] 控制是否允许选择，列表中可包含表示“全部”的空值项。
class AppDropdownItem<T> extends DropdownItem<T> {
  const AppDropdownItem({
    super.key,
    super.value,
    super.enabled,
    required super.child,
  });

  // 将两侧留白放在选项内，避免 dropdown_button2 4 把右侧留白加到箭头外面。
  @override
  Widget build(BuildContext context) =>
      Padding(padding: _itemPadding, child: super.build(context));
}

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
    required List<AppDropdownItem<T>> items,
    required this.value,
    required super.onChanged,
    super.isExpanded,
    super.style,
    Widget icon = const Icon(Icons.arrow_drop_down),
    EdgeInsetsGeometry? buttonPadding,
    Color? dropdownColor,
    BorderRadius borderRadius = AppThemeSizes.radiusLarge,
  }) : super(
         items: items,
         // 普通按钮的选中值由父组件控制，重建时传入只读快照即可。
         valueListenable: AlwaysStoppedAnimation<T?>(value),
         buttonStyleData: ButtonStyleData(padding: buttonPadding),
         menuItemStyleData: _itemStyle,
         iconStyleData: IconStyleData(icon: icon),
         dropdownStyleData: _menuStyle(borderRadius, dropdownColor),
       );

  final T? value;
}

/// 表单下拉选择器。用 [initialValue] 初始化字段，[items] 可含禁用项或空值项。
/// [onChanged] 接收选中的值，[hint] 与 [decoration] 提供占位文案和表单外观。
/// [isDense]、[isExpanded]、[icon] 和 [style] 控制按钮，[borderRadius] 控制菜单。
class AppDropdownFormField<T> extends StatefulWidget {
  const AppDropdownFormField({
    super.key,
    required this.items,
    required this.initialValue,
    required this.onChanged,
    this.hint,
    this.decoration,
    this.isDense = true,
    this.isExpanded = false,
    this.style,
    this.icon = const Icon(Icons.arrow_drop_down),
    this.borderRadius = AppThemeSizes.radiusLarge,
  });

  final List<AppDropdownItem<T>> items;
  final T? initialValue;
  final ValueChanged<T?>? onChanged;
  final Widget? hint;
  final InputDecoration? decoration;
  final bool isDense;
  final bool isExpanded;
  final TextStyle? style;
  final Widget icon;
  final BorderRadius borderRadius;

  @override
  State<AppDropdownFormField<T>> createState() =>
      _AppDropdownFormFieldState<T>();
}

class _AppDropdownFormFieldState<T> extends State<AppDropdownFormField<T>> {
  // 表单自行保留选择，只有外部初始值变化时才覆盖用户已选的内容。
  late final _selection = ValueNotifier<T?>(widget.initialValue);

  @override
  void didUpdateWidget(AppDropdownFormField<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialValue != widget.initialValue) {
      _selection.value = widget.initialValue;
    }
  }

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null && widget.items.isNotEmpty;
    final border =
        widget.decoration?.border ?? InputDecorationTheme.of(context).border;
    // 新版表单不再自带水波纹。外层只绘制 Hover 和按压反馈，点击、语义与焦点交给表单。
    return InkWell(
      canRequestFocus: false,
      enableFeedback: false,
      borderRadius: border is OutlineInputBorder ? border.borderRadius : null,
      excludeFromSemantics: true,
      onTapDown: enabled ? (_) {} : null,
      child: DropdownButtonFormField2<T>(
        items: widget.items,
        valueListenable: _selection,
        onChanged: enabled
            ? (value) {
                _selection.value = value;
                widget.onChanged?.call(value);
              }
            : null,
        hint: widget.hint == null
            ? null
            : Padding(padding: _itemPadding, child: widget.hint),
        decoration: widget.decoration,
        isDense: widget.isDense,
        isExpanded: widget.isExpanded,
        style: widget.style,
        iconStyleData: IconStyleData(icon: widget.icon),
        menuItemStyleData: _itemStyle,
        dropdownStyleData: _menuStyle(widget.borderRadius, null),
      ),
    );
  }
}
