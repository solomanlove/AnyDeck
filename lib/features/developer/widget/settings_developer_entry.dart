import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/config/app_build_version.dart';
import '../../../app/l10n/app_localizations.dart';
import '../../../app/settings/app_settings_controller.dart';
import '../../../app/widget/app_toast.dart';
import '../../../core/update/app_update_controller.dart';
import '../../widgets/update_notice_dot.dart';
import '../developer_options_screen.dart';

/// 设置页版本号与开发者选项入口复合组件。
///
/// 1. 展示当前软件版本号，并承载“连续点击 5 次激活开发者模式”彩蛋。
/// 2. 当开发者模式已激活时，下方自动浮现“开发者选项”二级菜单入口，点击即可跳转至开发者页面。
/// 3. 保留原有的“检查更新”按钮交互。
class SettingsDeveloperEntry extends ConsumerStatefulWidget {
  /// 创建设置页版本号与开发者选项入口
  ///
  /// [onCheckUpdate] 点击“检查更新”按钮的回调
  /// [brandGreen] 可选主色覆盖；省略时跟随当前 Theme 的 primary，支持实时换色。
  const SettingsDeveloperEntry({
    super.key,
    required this.onCheckUpdate,
    this.brandGreen,
  });

  /// 检查更新回调
  final VoidCallback onCheckUpdate;

  /// 可选主色覆盖；默认从当前 Theme 读取。
  final Color? brandGreen;

  @override
  ConsumerState<SettingsDeveloperEntry> createState() => _SettingsDeveloperEntryState();
}

class _SettingsDeveloperEntryState extends ConsumerState<SettingsDeveloperEntry> {
  /// 连续点击计数
  int _clickCount = 0;

  /// 上次点击时间戳，超过 2 秒未点击重置计数
  DateTime? _lastClickTime;

  /// 处理版本号区域的点击事件
  void _handleVersionTap() {
    final now = DateTime.now();
    // 超过 2 秒未点击则重新开始计数
    if (_lastClickTime == null || now.difference(_lastClickTime!) > const Duration(seconds: 2)) {
      _clickCount = 1;
    } else {
      _clickCount++;
    }
    _lastClickTime = now;

    final isDevMode = ref.read(appSettingsProvider).developerModeEnabled;
    if (isDevMode) {
      AppToast.show(
        context,
        context.l10n.t('developerOptionsAlreadyEnabled'),
        type: AppToastType.info,
      );
      return;
    }

    if (_clickCount >= 5) {
      _clickCount = 0;
      ref.read(appSettingsProvider.notifier).setDeveloperModeEnabled(true);
      // 触发轻微系统触觉反馈（如果支持）
      HapticFeedback.mediumImpact();
      AppToast.show(
        context,
        '🎉 ${context.l10n.t('developerOptionsEnabledTip')}',
        type: AppToastType.success,
      );
    } else if (_clickCount >= 2) {
      final remaining = 5 - _clickCount;
      AppToast.show(
        context,
        context.l10n.t('developerOptionsStepTip').replaceAll('{count}', '$remaining'),
        type: AppToastType.info,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);
    final theme = Theme.of(context);
    final newVersion = ref.watch(availableUpdateVersionProvider);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 版本号行（支持点击彩蛋触发）
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          onTap: _handleVersionTap,
          title: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(context.l10n.t('appVersion')),
            if (newVersion != null) UpdateNoticeDot(version: newVersion),
          ]),
          subtitle: Wrap(spacing: 10, children: [
            Text(appBuildVersion.isEmpty ? '—' : 'v$appBuildVersion'),
            if (newVersion != null)
              Text(context.l10n.t('updateAvailable').replaceAll('{version}', newVersion),
                  style: TextStyle(color: theme.colorScheme.primary)),
          ]),
          trailing: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: widget.brandGreen ?? theme.colorScheme.primary,
              foregroundColor: theme.colorScheme.onPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              elevation: 0,
            ),
            onPressed: widget.onCheckUpdate,
            child: Text(context.l10n.t('checkUpdate')),
          ),
        ),

        // 开发者选项入口（激活后展示）
        if (settings.developerModeEnabled) ...[
          const Divider(height: 1),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            title: Text(
              context.l10n.t('developerOptions'),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              context.l10n.t('developerOptionsDesc'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            trailing: const Icon(
              CupertinoIcons.chevron_right,
              size: 16,
            ),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const DeveloperOptionsScreen(),
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}
