import 'package:any_deck/app/theme/app_theme_sizes.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// 只缩小轨道和滑块，边缘仍能响应点击和拖动。
Widget _scaleSwitch(Widget control) => Transform.scale(
  scale: AppThemeSizes.switchScale,
  transformHitTests: false,
  child: control,
);

/// Material 和自适应开关共用桌面尺寸。
extension CompactMaterialSwitch on Switch {
  Widget compactSwitch() {
    if (defaultTargetPlatform != TargetPlatform.windows &&
        defaultTargetPlatform != TargetPlatform.linux) {
      return _scaleSwitch(this);
    }
    // 仅对开关使用与 macOS 相同的自适应绘制，不改变外层页面的平台行为。
    return _scaleSwitch(
      Builder(
        builder: (context) => Theme(
          data: Theme.of(context).copyWith(platform: TargetPlatform.macOS),
          child: this,
        ),
      ),
    );
  }
}

/// Cupertino 开关保留原生配色和动画。
extension CompactCupertinoSwitch on CupertinoSwitch {
  Widget compactSwitch() => _scaleSwitch(this);
}

/// 带自适应开关的设置行，仅缩放末尾开关。
///
/// [title]、[subtitle] 和 [contentPadding] 控制行文案和内边距。
/// [activeThumbColor] 和 [activeTrackColor] 可覆盖选中时的滑块与轨道色。
/// 使用时传入当前 [value] 和 [onChanged]，回调为空时整行禁用。
class CompactSwitchTile extends StatelessWidget {
  const CompactSwitchTile({
    super.key,
    required this.title,
    this.subtitle,
    this.contentPadding,
    this.activeThumbColor,
    this.activeTrackColor,
    required this.value,
    required this.onChanged,
  });

  final Widget title;
  final Widget? subtitle;
  final EdgeInsetsGeometry? contentPadding;
  final Color? activeThumbColor;
  final Color? activeTrackColor;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final change = onChanged;
    return MergeSemantics(
      child: ListTile(
        title: title,
        subtitle: subtitle,
        contentPadding: contentPadding,
        enabled: change != null,
        onTap: change == null ? null : () => change(!value),
        // 键盘焦点归整行，避免同一个设置出现两次焦点。
        trailing: ExcludeFocus(
          child: Switch.adaptive(
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            activeThumbColor: activeThumbColor,
            activeTrackColor: activeTrackColor,
            value: value,
            onChanged: change,
          ).compactSwitch(),
        ),
      ),
    );
  }
}
