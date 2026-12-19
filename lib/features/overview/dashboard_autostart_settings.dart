part of '../dashboard_screen.dart';

/// 设置页开机自启配置组件与逻辑扩展。
extension _SettingsTabAutoStartActions on _SettingsTab {
  /// 构建开机自启设置项，仅在支持登录项的桌面端展示。
  ///
  /// [context]: 构建上下文，用于获取主题与本地化文案。
  /// [ref]: Riverpod 引用，用于监听与调用设置状态。
  /// [brandGreen]: 品牌主绿色。
  Widget _buildAutoStartSettingRow(
    BuildContext context,
    WidgetRef ref,
    Color brandGreen,
  ) {
    if (!Platform.isMacOS && !Platform.isWindows && !Platform.isLinux) {
      return const SizedBox.shrink();
    }

    return _buildSettingRow(
      context,
      label: context.l10n.t('launchAtStartup'),
      subtitle: context.l10n.t('launchAtStartupDesc'),
      child: const AutoStartSettingControl(),
    );
  }
}
