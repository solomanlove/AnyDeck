import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/app_theme_sizes.dart';
import '../../widgets/update_notice_dot.dart';
import '../settings/settings_item.dart';

/// 窄窗口设置分类栏，放在正文滚动区上方。
///
/// [categories] 仅包含有内容的分类，[selected] 在全局搜索时为空。
/// 点击时通过 [onSelected] 通知工作区切换正文，[newVersion] 用于关于页更新提示。
class SettingsCategoryTabs extends StatefulWidget {
  const SettingsCategoryTabs({
    super.key,
    required this.categories,
    required this.selected,
    required this.onSelected,
    this.newVersion,
  });

  final Iterable<SettingsCategory> categories;
  final SettingsCategory? selected;
  final ValueChanged<SettingsCategory> onSelected;
  final String? newVersion;

  @override
  State<SettingsCategoryTabs> createState() => _SettingsCategoryTabsState();
}

class _SettingsCategoryTabsState extends State<SettingsCategoryTabs> {
  final _scroll = ScrollController(keepScrollOffset: false);
  final _keys = <SettingsCategory, GlobalKey>{};
  static const _duration = Duration(milliseconds: 180);
  static const _arrowWidth = 32.0;
  bool _before = false;
  bool _after = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_updateEdges);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(SettingsCategoryTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _revealSelected(animate: true);
      });
    }
  }

  // 只在两端可滚动状态变化时重建，避免滚动过程中反复绘制整行。
  void _updateEdges() {
    final position = _scroll.position;
    final before = position.extentBefore > 0;
    final after = position.extentAfter > 0;
    if (_before == before && _after == after) return;
    setState(() {
      _before = before;
      _after = after;
    });
  }

  // 只定位横向视口，不干扰搜索命中行或分类正文的纵向滚动位置。
  void _revealSelected({bool animate = false}) {
    final target = _keys[widget.selected]?.currentContext?.findRenderObject();
    if (target == null) return;
    _scroll.position.ensureVisible(
      target,
      alignment: 0.5,
      duration: animate ? _duration : Duration.zero,
      curve: Curves.easeOut,
    );
  }

  // 横向触控板事件由 Scrollable 处理，普通鼠标滚轮映射到横轴。
  void _onSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dx != 0) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      _scroll.position.pointerScroll(event.scrollDelta.dy);
    });
  }

  Widget _arrow(bool forward) {
    return Positioned(
      left: forward ? null : 0,
      right: forward ? 0 : null,
      top: 0,
      bottom: 0,
      width: _arrowWidth,
      child: IconButton(
        key: ValueKey(forward ? 'settings-tabs-next' : 'settings-tabs-back'),
        tooltip: forward
            ? MaterialLocalizations.of(context).nextPageTooltip
            : MaterialLocalizations.of(context).previousPageTooltip,
        padding: EdgeInsets.zero,
        icon: Icon(forward ? Icons.chevron_right : Icons.chevron_left),
        onPressed: () {
          final position = _scroll.position;
          final step = position.viewportDimension * 0.8;
          _scroll.animateTo(
            (position.pixels + (forward ? step : -step)).clamp(
              0.0,
              position.maxScrollExtent,
            ),
            duration: _duration,
            curve: Curves.easeOut,
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final opaque = colors.surface;
    return SizedBox(
      height: AppThemeSizes.navigationItemHeight,
      // 箭头覆盖在滚动区上方，显隐时不占位，也不改变滚动范围。
      child: Stack(
        children: [
          Positioned.fill(
            child: Listener(
              onPointerSignal: _onSignal,
              child: NotificationListener<ScrollMetricsNotification>(
                // 首次布局、窗口缩放或语言变化后校准选中项与两侧箭头。
                onNotification: (_) {
                  _revealSelected();
                  _updateEdges();
                  return false;
                },
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (bounds) {
                    // 箭头下方完全透明，向内渐显，避免图标与文字重叠。
                    final edge = (_arrowWidth / bounds.width).clamp(0.0, 0.45);
                    return LinearGradient(
                      colors: [
                        _before ? Colors.transparent : opaque,
                        opaque,
                        opaque,
                        _after ? Colors.transparent : opaque,
                      ],
                      stops: [edge, edge + 0.04, 0.96 - edge, 1 - edge],
                    ).createShader(bounds);
                  },
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context)
                        .copyWith(scrollbars: false),
                    child: SingleChildScrollView(
                      key: const ValueKey('settings-tabs'),
                      controller: _scroll,
                      scrollDirection: Axis.horizontal,
                      // 加上 Tab 内部的 12px，首尾文字与正文对齐。
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Row(
                        children: [
                          for (final category in widget.categories)
                            _tab(category, colors),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (_before) _arrow(false),
          if (_after) _arrow(true),
        ],
      ),
    );
  }

  Widget _tab(SettingsCategory category, ColorScheme colors) {
    final selected = category == widget.selected;
    return Semantics(
      key: _keys.putIfAbsent(category, GlobalKey.new),
      selected: selected,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: ValueKey('settings-tab-${category.name}'),
          borderRadius: AppThemeSizes.radiusNavigation,
          onTap: () {
            // 手动横滚后再次点击当前项也要恢复完整显示。
            if (selected) _revealSelected(animate: true);
            widget.onSelected(category);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            // 下划线跟随文字行高，保留整行点击区域和原有文字中心。
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 2),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      width: 2,
                      color: selected ? colors.primary : Colors.transparent,
                    ),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    Text(
                      context.l10n.t(category.labelKey),
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: selected
                            ? colors.primary
                            : colors.onSurfaceVariant,
                      ),
                    ),
                    if (category == SettingsCategory.about &&
                        widget.newVersion != null)
                      UpdateNoticeDot(version: widget.newVersion!),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
