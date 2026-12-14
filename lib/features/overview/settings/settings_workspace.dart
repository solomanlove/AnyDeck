import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/app_theme_colors.dart';
import '../../../app/theme/app_theme_sizes.dart';
import '../../../app/widget/app_dropdown.dart';
import '../../../app/widget/app_navigation_item.dart';
import '../../../app/widget/settings_group.dart';
import '../../widgets/update_notice_dot.dart';
import '../widget/settings_search_header.dart';
import 'settings_item.dart';

export '../../../app/widget/settings_group.dart'
    show SettingsControlRow, SettingsSectionCard;

/// 设置分类导航与全局搜索，不修改设置值。
///
/// items 提供目录和原有控件；默认以标准设置卡片分组，可用 cardBuilder 替换分组外观。
/// 可用宽度不足 900px 时改用分类下拉框，各分类保留独立滚动位置。
class SettingsWorkspace extends StatefulWidget {
  const SettingsWorkspace({
    super.key,
    this.newVersion,
    required this.items,
    this.cardBuilder,
  });

  /// 有更新时在宽、窄布局的「关于」分类旁显示标记。
  final String? newVersion;
  final List<SettingsItem> items;
  final Widget Function(String title, List<Widget> children)? cardBuilder;

  @override
  State<SettingsWorkspace> createState() => _SettingsWorkspaceState();
}

class _SettingsWorkspaceState extends State<SettingsWorkspace> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  final _anchors = <String, GlobalKey>{};
  final _offsets = <SettingsCategory, double>{};
  SettingsCategory _category = SettingsCategory.general;
  String _query = '';
  String? _highlighted;
  int _navigation = 0;

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _rememberPosition() {
    if (_query.isEmpty && _scroll.hasClients) {
      _offsets[_category] = _scroll.offset;
    }
  }

  void _setQuery(String value) {
    _rememberPosition();
    _navigation++;
    setState(() => _query = value.trim());
    if (_query.isEmpty) _restorePosition();
  }

  void _restorePosition() {
    final navigation = ++_navigation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || navigation != _navigation || !_scroll.hasClients) return;
      _scroll.jumpTo(
        (_offsets[_category] ?? 0).clamp(0, _scroll.position.maxScrollExtent),
      );
    });
  }

  void _selectCategory(SettingsCategory category) {
    _rememberPosition();
    _search.clear();
    setState(() {
      _category = category;
      _query = '';
      _highlighted = null;
    });
    _restorePosition();
  }

  /// 先挂载目标分类，再定位设置行；异步回调受导航版本保护。
  void _openResult(SettingsItem item) {
    final label = item.resultLabel(_query);
    final navigation = ++_navigation;
    _search.clear();
    FocusScope.of(context).unfocus();
    setState(() {
      _category = item.category;
      _query = '';
      _highlighted = item.id;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || navigation != _navigation) return;
      final anchor = _anchors[item.id]?.currentContext;
      if (anchor == null) return;
      // 快捷键、通知等复合控件直接定位到命中的具体文案。
      BuildContext target = anchor;
      void visit(Element element) {
        final widget = element.widget;
        if (widget is Text && widget.data == label) target = element;
        element.visitChildren(visit);
      }

      (anchor as Element).visitChildren(visit);
      Scrollable.ensureVisible(target, alignment: 0.15);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSearchHeader(controller: _search, onChanged: _setQuery),
        Expanded(child: _buildContent(context)),
      ],
    );
  }

  Widget _buildContent(BuildContext context) {
    final l10n = context.l10n;
    // 平台专属分类只在存在内容时出现，避免非 macOS 展示空的权限页。
    final categories = SettingsCategory.values.where(
      (category) => widget.items.any((item) => item.category == category),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 900;
        final inset = narrow ? 16.0 : 24.0;
        // 卡片和搜索结果在视口内留白，让右侧滚动条和正文底边贴齐工作区。
        final contentPadding = EdgeInsets.fromLTRB(inset, inset, inset, 0);
        return Flex(
          direction: narrow ? Axis.vertical : Axis.horizontal,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (narrow)
              Padding(
                padding: contentPadding,
                child: AppDropdownFormField<SettingsCategory>(
                  key: ValueKey('settings-category-${_category.name}'),
                  initialValue: _category,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: l10n.t('settingsCategory'),
                    border: const OutlineInputBorder(),
                  ),
                  items: [
                    for (final category in categories)
                      AppDropdownItem(
                        value: category,
                        child: category == SettingsCategory.about && widget.newVersion != null
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(l10n.t(category.labelKey)),
                                  const SizedBox(width: 8),
                                  UpdateNoticeDot(version: widget.newVersion!),
                                ],
                              )
                            : Text(l10n.t(category.labelKey)),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) _selectCategory(value);
                  },
                ),
              )
            else
              Padding(
                padding: EdgeInsets.fromLTRB(inset, inset, 0, inset),
                child: SizedBox(
                  key: const ValueKey('settings-category-navigation'),
                  width: 160,
                  child: ListView(
                    children: [
                      for (final category in categories)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Tooltip(
                            message: l10n.t(category.labelKey),
                            child: AppNavigationItem(
                              key: ValueKey('settings-nav-${category.name}'),
                              selected: _category == category && _query.isEmpty,
                              icon: category.icon,
                              label: l10n.t(category.labelKey),
                              trailing:
                                  category == SettingsCategory.about &&
                                      widget.newVersion != null
                                  ? Padding(
                                      padding: const EdgeInsets.only(right: 10),
                                      child: UpdateNoticeDot(
                                        version: widget.newVersion!,
                                      ),
                                    )
                                  : null,
                              onTap: () => _selectCategory(category),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            Expanded(
              child: ScrollbarTheme(
                data: ScrollbarTheme.of(context).copyWith(crossAxisMargin: 0),
                child: _query.isEmpty
                    ? _buildCategory(context, contentPadding)
                    : _buildResults(context, contentPadding),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCategory(BuildContext context, EdgeInsets padding) {
    final items = widget.items.where((item) => item.category == _category);
    final sections = <String, List<Widget>>{};
    for (final item in items) {
      final child = Container(
        key: _anchors.putIfAbsent(item.id, GlobalKey.new),
        decoration: BoxDecoration(
          border: _highlighted == item.id
              ? Border(
                  left: BorderSide(
                    color: Theme.of(context).colorScheme.primary,
                    width: 3,
                  ),
                )
              : null,
        ),
        child: item.child,
      );
      (sections[item.section] ??= []).add(child);
    }
    // 由拖动列表自身接收滚轮和边缘滚动，避免与外层滚动视图争抢手势。
    if (items.length == 1 && items.single.scrollsInternally) {
      return Padding(
        key: ValueKey('settings-content-${_category.name}'),
        padding: padding.copyWith(bottom: padding.top),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: sections.values.single.single,
          ),
        ),
      );
    }
    final cards = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 24,
      children: [
        for (final section in sections.entries)
          if (items.any(
            (item) => item.section == section.key && item.standalone,
          ))
            Column(children: section.value)
          else
            widget.cardBuilder?.call(section.key, section.value) ??
                SettingsSectionCard(
                  title: section.key,
                  children: section.value,
                ),
      ],
    );
    // 核心依赖共用一条生效说明，提示条与下方卡片对齐。
    final showPathHint = _category == SettingsCategory.dependencies;
    final theme = Theme.of(context);
    return SingleChildScrollView(
      key: ValueKey('settings-content-${_category.name}'),
      controller: _scroll,
      padding: padding,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: showPathHint
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 16,
                  children: [
                    Container(
                      key: const ValueKey('tool-path-effect-banner'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: theme.environmentWarningBackground,
                        borderRadius: AppThemeSizes.radiusMedium,
                      ),
                      child: Row(
                        spacing: 8,
                        children: [
                          Icon(
                            Icons.info_outline,
                            size: 18,
                            color: theme.environmentWarningForeground,
                          ),
                          Expanded(
                            child: Text(
                              context.l10n.t('toolPathEffect'),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.environmentWarningForeground,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    cards,
                  ],
                )
              : cards,
        ),
      ),
    );
  }

  Widget _buildResults(BuildContext context, EdgeInsets padding) {
    final l10n = context.l10n;
    final results = widget.items
        .where((item) => item.matches(_query, l10n.t(item.category.labelKey)))
        .toList();
    if (results.isEmpty) {
      return Center(
        child: Padding(
          padding: padding.copyWith(top: 0),
          child: Text(l10n.t('settingsSearchEmpty')),
        ),
      );
    }
    return ListView.builder(
      key: const ValueKey('settings-search-results'),
      padding: padding,
      itemCount: results.length,
      itemBuilder: (context, index) {
        final item = results[index];
        return ListTile(
          key: ValueKey('settings-result-${item.id}'),
          leading: Icon(item.category.icon),
          title: Text(item.resultLabel(_query)),
          subtitle: Text(
            '${l10n.t(item.category.labelKey)} · ${item.section}'
            '${item.description.isEmpty ? '' : '\n${item.description}'}',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _openResult(item),
        );
      },
    );
  }
}
