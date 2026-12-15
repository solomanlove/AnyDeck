part of '../dashboard_screen.dart';

/// 先处理系统通知和 ADB 环境引导，再允许首页显示已发现的版本更新。
extension _DashboardStartupPrompts on _DashboardScreenState {
  Future<void> _runStartupPrompts() async {
    if (!mounted) return;
    final guide = ref.read(quickStartProvider);
    final clicks = await ref.read(macNotificationBridgeProvider).ready();
    if (!mounted) return;
    for (final click in clicks) {
      _handleNotificationClick(click);
    }
    // 新用户在页面内处理工具缺失，沿用启动诊断的同一次检查。
    if (guide.pending || guide.connectedId != null) {
      final adb = ref.read(adbEnvironmentProvider);
      if (adb.status == AdbEnvironmentStatus.unknown) {
        await ref.read(adbEnvironmentProvider.notifier).startupCheck;
      }
      return;
    }
    await ref
        .read(adbEnvironmentProvider.notifier)
        .checkAndPromptIfNeeded(context);
  }
}
