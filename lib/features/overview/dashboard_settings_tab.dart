part of '../dashboard_screen.dart';

/// 设置仅负责目录编排；分类切换与搜索状态由独立 Workspace 管理。
class _SettingsTab extends ConsumerWidget {
  const _SettingsTab({required this.quit});

  final Future<void> Function() quit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SettingsWorkspace(
      newVersion: ref.watch(availableUpdateVersionProvider),
      items: [
        ..._catalogItems(context, ref),
        deviceTabSettingsItem(context),
        ..._mediaItems(context, ref),
        if (Platform.isMacOS || (Platform.isWindows && HostMediaCapabilities.current.capture))
          desktopExtensionSettingsItem(context, phoneToolsOnly: Platform.isWindows),
        ...buildToolPathSettingsItems(context),
      ],
    );
  }
}
