import 'package:any_deck/app/widget/compact_switch.dart';
import 'package:any_deck/app/theme/app_theme.dart';
import 'package:any_deck/app/l10n/app_localizations.dart';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controller/mcp_server_controller.dart';

/// MCP 工具清单：默认收起，展开后可搜索、筛选和配置工具权限。
class McpToolsToggleList extends ConsumerStatefulWidget {
  const McpToolsToggleList({super.key});

  @override
  ConsumerState<McpToolsToggleList> createState() => _McpToolsToggleListState();
}

class _McpToolsToggleListState extends ConsumerState<McpToolsToggleList> {
  String _selectedCategory = 'all';
  String _searchQuery = '';
  String _platform = 'all';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final state = ref.watch(mcpServerProvider);
    final controller = ref.read(mcpServerProvider.notifier);
    final tools = state.registeredTools;
    final disabledNames = state.config.disabledToolNames;

    // 过滤工具列表
    final filteredTools = tools.where((tool) {
      final matchesCategory = _selectedCategory == 'all' || tool.category == _selectedCategory;
      final query = _searchQuery.trim().toLowerCase();
      final matchesSearch = query.isEmpty ||
          tool.name.toLowerCase().contains(query) ||
          tool.description.toLowerCase().contains(query);
      return matchesCategory && matchesSearch && (_platform == 'all' || tool.platforms.contains(_platform));
    }).toList();

    const categories = [
      {'key': 'all', 'label': '全部'},
      {'key': 'device', 'label': '设备状态'},
      {'key': 'ui', 'label': 'UI/视觉'},
      {'key': 'app', 'label': '应用管理'},
      {'key': 'log', 'label': '日志排查'},
      {'key': 'file', 'label': '文件传输'},
      {'key': 'shell', 'label': '受控Shell'},
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: ExpansionTile(
          initiallyExpanded: false,
          // 收起时保留搜索输入和分类筛选，仅改变清单的可见状态。
          maintainState: true,
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(top: 8),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          shape: const Border(),
          collapsedShape: const Border(),
          leading: Icon(Icons.build_circle_outlined,
              size: 20, color: theme.colorScheme.primary),
          title: Text(
            context.l10n.t('mcpToolsListTitle').replaceAll('{count}', '${tools.length}'),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          children: [
            Wrap(spacing: 8, children: ['all', 'android', 'harmony', 'ios'].map((p) => ChoiceChip(
              label: Text(p == 'all' ? context.l10n.t('mcpPlatformAll') : p == 'harmony' ? 'HarmonyOS' : p == 'ios' ? 'iOS' : 'Android'),
              selected: _platform == p,
              selectedColor: theme.colorScheme.primaryContainer,
              checkmarkColor: theme.colorScheme.onPrimaryContainer,
              labelStyle: TextStyle(
                color: _platform == p ? theme.colorScheme.onPrimaryContainer : null,
              ),
              onSelected: (_) => setState(() => _platform = p),
            )).toList()),
            const SizedBox(height: 12),
            Text(
              context.l10n.t('mcpToolsIntro'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
              ),
            ),
            const SizedBox(height: 12),
            // 分类与搜索保持同一行；窄窗口下分类可横向滚动。
            Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: 8,
                      children: categories.map((cat) {
                        final isSelected = _selectedCategory == cat['key'];
                        return ChoiceChip(
                          label: Text(cat['label']!),
                          selected: isSelected,
                          selectedColor: theme.colorScheme.primaryContainer,
                          checkmarkColor: theme.colorScheme.onPrimaryContainer,
                          labelStyle: TextStyle(
                            fontSize: 12,
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                            color: isSelected ? theme.colorScheme.onPrimaryContainer : null,
                          ),
                          onSelected: (selected) {
                            if (selected) {
                              setState(() {
                                _selectedCategory = cat['key']!;
                              });
                            }
                          },
                        );
                      }).toList(),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 220,
                  height: 36,
                  child: TextField(
                    decoration: InputDecoration(
                      hintText: '搜索工具名或描述...',
                      prefixIcon: const Icon(CupertinoIcons.search, size: 16),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                      border: const OutlineInputBorder(
                        borderRadius: AppThemeSizes.radiusNavigation,
                      ),
                    ),
                    onChanged: (val) {
                      setState(() {
                        _searchQuery = val;
                      });
                    },
                  ),
                ),
              ],
            ),
            const Divider(height: 24),
            if (filteredTools.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24.0),
                child: Center(
                  child: Text(
                    '未找到匹配的工具',
                    style: TextStyle(
                      color: isDark ? Colors.grey.shade500 : Colors.grey.shade400,
                    ),
                  ),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: filteredTools.length,
                separatorBuilder: (context, index) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final tool = filteredTools[index];
                  final isEnabled = !disabledNames.contains(tool.name);

                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8.0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          margin: const EdgeInsets.only(top: 2),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: _getCategoryColor(tool.category).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: _getCategoryColor(tool.category).withValues(alpha: 0.3),
                            ),
                          ),
                          child: Text(
                            tool.category.toUpperCase(),
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: _getCategoryColor(tool.category),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    tool.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                      fontFamily: 'monospace',
                                    ),
                                  ),
                                  if (tool.isDangerous) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: Colors.red.withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text(
                                        '高危拦截',
                                        style: TextStyle(
                                          color: Colors.redAccent,
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text('${context.l10n.t('mcpPlatformTools')}: ${tool.platforms.join(', ')}'),
                              Text(
                                tool.description,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                                ),
                              ),
                              if (tool.inputSchema['properties'] != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  '参数: ${(tool.inputSchema['properties'] as Map<String, dynamic>).keys.join(', ')}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontFamily: 'monospace',
                                    color: isDark ? Colors.grey.shade500 : Colors.grey.shade500,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Switch.adaptive(
                          value: isEnabled,
                          activeThumbColor: theme.colorScheme.onPrimary,
                          activeTrackColor: theme.colorScheme.primary,
                          onChanged: (val) {
                            controller.toggleTool(tool.name, val);
                          },
                        ).compactSwitch(),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Color _getCategoryColor(String category) {
    switch (category) {
      case 'device':
        return Colors.blue;
      case 'ui':
        return Colors.purple;
      case 'app':
        return Colors.teal;
      case 'log':
        return Colors.orange;
      case 'file':
        return Colors.amber.shade800;
      case 'shell':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }
}
