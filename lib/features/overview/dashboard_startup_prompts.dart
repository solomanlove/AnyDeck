part of '../dashboard_screen.dart';

/// 先处理系统通知和 ADB 环境引导，再允许首页显示已发现的版本更新。
extension _DashboardStartupPrompts on _DashboardScreenState {
  Future<void> _runStartupPrompts() async {
    if (!mounted) return;
    final clicks = await ref.read(macNotificationBridgeProvider).ready();
    if (!mounted) return;
    for (final click in clicks) {
      _handleNotificationClick(click);
    }
    await ref
        .read(adbEnvironmentProvider.notifier)
        .checkAndPromptIfNeeded(context);
  }
}
