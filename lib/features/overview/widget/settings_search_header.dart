import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/app_theme_sizes.dart';
import '../../widgets/dashboard_header_bar.dart';

/// 设置页标题栏，右侧常驻可直接输入的全局搜索框。
///
/// 放在设置分类导航上方。[controller] 由 Workspace 持有，选中结果时可清空输入。
/// 输入和点击清除按钮都会通过 [onChanged] 更新正文中的搜索结果。
class SettingsSearchHeader extends StatelessWidget {
  const SettingsSearchHeader({
    super.key,
    required this.controller,
    required this.onChanged,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return LayoutBuilder(
      builder: (context, constraints) => DashboardHeaderBar(
        title: l10n.t('settings'),
        subtitle: l10n.t('settingsDesc'),
        trailing: SizedBox(
          // 窄窗口按工作区宽度收缩，为同一行的标题预留空间。
          width: math.min(240, constraints.maxWidth * 0.45),
          child: TextField(
            key: const ValueKey('settings-search'),
            controller: controller,
            onChanged: onChanged,
            style: Theme.of(context).textTheme.bodyMedium,
            decoration: InputDecoration(
              hintText: l10n.t('settingsSearchHint'),
              isDense: true,
              contentPadding: AppThemeSizes.searchFieldContentPadding,
              prefixIconConstraints: AppThemeSizes.searchFieldIconConstraints,
              suffixIconConstraints: AppThemeSizes.searchFieldIconConstraints,
              prefixIcon: const Icon(Icons.search, size: 18),
              suffixIcon: controller.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: l10n.t('settingsClearSearch'),
                      icon: const Icon(Icons.close, size: 16),
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        controller.clear();
                        onChanged('');
                      },
                    ),
              border: const OutlineInputBorder(
                borderRadius: AppThemeSizes.radiusNavigation,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
