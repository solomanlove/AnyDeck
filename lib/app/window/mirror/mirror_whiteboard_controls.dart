import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../../features/control/whiteboard/mirror_whiteboard_controller.dart';
import '../../theme/app_theme_colors.dart';
import '../../theme/app_theme_sizes.dart';
import 'mirror_toolbar_button.dart';

/// 投屏工具栏的白板入口和颜色、撤销、清空操作。
/// controller 属于当前窗口，点击画笔后才展示其余三个操作。
/// 用法：放入投屏右侧工具栏，并与视频画布共享同一个 controller。
class MirrorWhiteboardControls extends StatelessWidget {
  const MirrorWhiteboardControls({super.key, required this.controller});

  /// 当前窗口的白板状态；用于切换绘制、颜色和笔迹历史。
  final MirrorWhiteboardController controller;

  static const colors = <(Color, String)>[
    (Colors.red, 'screenshotEditColorRed'),
    (Colors.yellow, 'screenshotEditColorYellow'),
    (Colors.green, 'screenshotEditColorGreen'),
    (Colors.blue, 'screenshotEditColorBlue'),
    (Colors.black, 'screenshotEditColorBlack'),
    (Colors.white, 'screenshotEditColorWhite'),
  ];

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => _buildGroup(
        context,
        children: [
          MirrorToolbarButton(
            key: const ValueKey('mirror-whiteboard-toggle'),
            shortcut: MirrorShortcut.whiteboard,
            icon: Icon(
              CupertinoIcons.paintbrush,
              color: controller.active
                  ? Theme.of(context).colorScheme.primary
                  : null,
            ),
            tooltip: context.l10n.t(
              controller.active
                  ? 'mirrorWhiteboardClose'
                  : 'mirrorWhiteboardOpen',
            ),
            onPressed: controller.toggle,
          ),
          if (controller.active) ...[
            PopupMenuButton<Color>(
              menuPadding: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              key: const ValueKey('mirror-whiteboard-color'),
              tooltip: context.l10n.t('mirrorWhiteboardColor'),
              onSelected: controller.setColor,
              color: Theme.of(context).appColors.panelSurface,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: AppThemeSizes.radiusLarge,
                side: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              constraints: const BoxConstraints.tightFor(width: 120),
              itemBuilder: (_) => [_ColorPalette(controller.color)],
              child: SizedBox.square(
                dimension: 28,
                child: Center(child: _ColorDot(controller.color)),
              ),
            ),
            MirrorToolbarButton(
              key: const ValueKey('mirror-whiteboard-undo'),
              icon: const Icon(CupertinoIcons.arrow_uturn_left),
              tooltip: context.l10n.t('screenshotEditUndo'),
              onPressed: controller.canUndo ? controller.undo : null,
            ),
            MirrorToolbarButton(
              key: const ValueKey('mirror-whiteboard-clear'),
              icon: const Icon(CupertinoIcons.clear),
              tooltip: context.l10n.t('mirrorWhiteboardClear'),
              onPressed: controller.canUndo ? controller.clear : null,
            ),
          ],
        ],
      ),
    );
  }

  // 整组共用主题选中底色，保留各按钮独立的悬停和点击反馈。
  Widget _buildGroup(BuildContext context, {required List<Widget> children}) {
    return Material(
      key: const ValueKey('mirror-whiteboard-group'),
      color: controller.active
          ? Theme.of(context).navigationSelectedBackground
          : Colors.transparent,
      borderRadius: AppThemeSizes.radiusMedium,
      child: Column(mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}

/// 用一个菜单条目承载两行色块，保留弹窗对画布点击的拦截。
class _ColorPalette extends PopupMenuEntry<Color> {
  const _ColorPalette(this.selected);

  final Color selected;

  @override
  double get height => 84;

  @override
  bool represents(Color? value) => value == selected;

  @override
  State<_ColorPalette> createState() => _ColorPaletteState();
}

class _ColorPaletteState extends State<_ColorPalette> {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(6),
      child: Wrap(
        children: [
          for (final (color, label) in MirrorWhiteboardControls.colors)
            Semantics(
              selected: color == widget.selected,
              child: IconButton(
                tooltip: context.l10n.t(label),
                constraints: const BoxConstraints.tightFor(
                  width: 36,
                  height: 36,
                ),
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.standard,
                style: IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () => Navigator.of(context).pop(color),
                icon: _ColorDot(color, selected: color == widget.selected),
              ),
            ),
        ],
      ),
    );
  }
}

/// 入口与色盘共用描边，避免白色或黑色画笔融入工具栏背景。
class _ColorDot extends StatelessWidget {
  const _ColorDot(this.color, {this.selected = false});

  final Color color;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        border: Border.all(
          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.3),
        ),
      ),
      child: selected
          ? Icon(
              Icons.check_rounded,
              size: 16,
              color: color.computeLuminance() > 0.18
                  ? Colors.black
                  : Colors.white,
            )
          : null,
    );
  }
}
