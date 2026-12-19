part of '../dashboard_screen.dart';

class _WechatStyleShell extends ConsumerWidget {
  const _WechatStyleShell({
    required this.title,
    required this.selectedDevice,
    required this.isAirplayReceiverRunning,
    required this.child,
  });

  final String title;
  final DiscoveredDevice? selectedDevice;
  final bool isAirplayReceiverRunning;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 主窗口常驻所有者，恢复 Wi-Fi 自动准备规则不依赖打开设备管理或共享弹窗。
    ref.watch(deviceShareServiceProvider);
    final selectedTool = ref.watch(selectedToolTabProvider);
    // 导航和窗口控件始终使用应用主题，设备页中性配色只作用于正文。
    final theme = Theme.of(context);
    final workspaceTheme = selectedTool == -1
        ? buildDeviceWorkspaceTheme(theme)
        : theme;
    final navigation = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PrimaryRail(
          selectedDevice: selectedDevice,
          isAirplayReceiverRunning: isAirplayReceiverRunning,
        ),
        // 独立分隔线不被工作区子页面背景遮住。
        VerticalDivider(
          key: const Key('dashboardNavigationDivider'),
          width: AppThemeSizes.borderWidth,
          thickness: AppThemeSizes.borderWidth,
          color: workspaceTheme.colorScheme.outlineVariant,
        ),
      ],
    );
    final hasDeviceHeader = (selectedDevice == null || selectedTool == -1) &&
        selectedTool != -2 &&
        selectedTool != -3 &&
        selectedTool != -4 &&
        selectedTool != -5 &&
        selectedTool != 12 &&
        selectedTool != 13 &&
        selectedTool != 14;
    final workspace = Theme(
      data: workspaceTheme,
      child: DesktopWorkspaceSurface(
        key: const Key('dashboardWorkspaceSurface'),
        child: Column(
          children: [
            Expanded(
              child: ConsoleDock(
                child: Column(
                  children: [
                    if (hasDeviceHeader) _ContentTitleBar(title: title),
                    Expanded(child: child),
                  ],
                ),
              ),
            ),
            const HostNetworkFooter(),
          ],
        ),
      ),
    );
    final chrome = DesktopChromePolicy.current;
    if (!chrome.usesIntegratedMainBar) {
      return Row(children: [navigation, Expanded(child: workspace)]);
    }

    return Consumer(
      builder: (context, ref, _) {
        final narrow = PrimaryRail.usesNarrowRail(context);
        // 窄窗固定使用顶栏，自动折叠不改变宽窗的手动选择。
        final visible = !narrow && ref.watch(sidebarVisibleProvider);
        // 顶栏锚定窗口右缘，随预留高度滑入，避免中途盖住页面标题。
        final windowBar = visible
            ? const DragToMoveArea(child: SizedBox.expand())
            : Stack(
                children: [
                  Positioned(
                    right: 0,
                    bottom: 0,
                    width: MediaQuery.sizeOf(context).width,
                    height: chrome.sidebarTopInset,
                    child: _DashboardNavigation(
                      isTop: true,
                      selectedDevice: selectedDevice,
                      isAirplayReceiverRunning: isAirplayReceiverRunning,
                    ),
                  ),
                ],
              );
        const duration = Duration(milliseconds: 200);
        return Stack(
          fit: StackFit.expand,
          children: [
            Row(
              children: [
                // 动画结束即移除侧栏，避免隐藏的导航继续监听设备和服务状态。
                TweenAnimationBuilder<double>(
                  duration: duration,
                  curve: Curves.easeInOut,
                  tween: Tween(end: visible ? 1.0 : 0.0),
                  builder: (context, factor, child) => factor == 0
                      ? const SizedBox.shrink()
                      : ClipRect(
                          child: Align(
                            alignment: Alignment.centerRight,
                            widthFactor: factor,
                            child: child,
                          ),
                        ),
                  child: ExcludeFocus(
                    excluding: !visible,
                    child: ExcludeSemantics(
                      excluding: !visible,
                      child: IgnorePointer(ignoring: !visible, child: navigation),
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    children: [
                      // 全部页面在侧栏折叠时共用一行窗口控件，正文始终留在原树中。
                      AnimatedContainer(
                        duration: duration,
                        curve: Curves.easeInOut,
                        height: !visible ? chrome.sidebarTopInset : 0,
                        color: theme.navigationSurface,
                        child: windowBar,
                      ),
                      Expanded(child: workspace),
                    ],
                  ),
                ),
              ],
            ),
            if (!narrow)
              Positioned(
                left: chrome.mainToolbarLeadingInset,
                top: 4,
                child: Material(
                  type: MaterialType.transparency,
                  child: DashboardSidebarToggleButton(
                    visible: visible,
                    onPressed: () =>
                        ref.read(sidebarVisibleProvider.notifier).toggle(),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ContentTitleBar extends ConsumerWidget {
  const _ContentTitleBar({required this.title});

  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final windowWidth = MediaQuery.sizeOf(context).width;
    final stackControls = windowWidth <= 490;
    final chrome = DesktopChromePolicy.current;
    final labelSize = MediaQuery.textScalerOf(context).scale(13);
    return LayoutBuilder(
      builder: (context, constraints) {
        // 主窗口按钮已由 Shell 避让，窄屏不再重复增加顶部留白。
        final inset = _DeviceTableLayout.insetFor(windowWidth);
        final padding = stackControls && !chrome.usesIntegratedMainBar
            ? EdgeInsets.fromLTRB(inset, 32, inset, 12)
            : EdgeInsets.symmetric(horizontal: inset);
        // 先折叠刷新文案，空间更小时连接入口也以图标和 Tooltip 提供。
        final available = constraints.maxWidth - padding.horizontal;
        final scale = labelSize / 13;
        return _buildHeader(
          context,
          ref,
          padding: padding,
          compact: chrome.usesIntegratedMainBar
              ? available < 480 * scale
              : stackControls,
          showConnectionLabel: chrome.usesIntegratedMainBar
              ? available >= 320 * scale
              : !stackControls || labelSize <= 16,
        );
      },
    );
  }

  Widget _buildHeader(
    BuildContext context,
    WidgetRef ref, {
    required EdgeInsets padding,
    required bool compact,
    required bool showConnectionLabel,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return DashboardHeaderBar(
      key: const Key('deviceManagementHeader'),
      title: context.l10n.t('devices'),
      subtitle: context.l10n.t('deviceWorkspaceSubtitle'),
      padding: padding,
      actions: [
        if (ref.watch(windowIdProvider).isEmpty)
          if (MediaQuery.sizeOf(context).width >= 900)
            TextButton.icon(
              key: const Key('quickStartHelp'),
              onPressed: () => _showQuickStartHelp(context, ref),
              icon: const Icon(Icons.help_outline, size: 17),
              label: Text(context.l10n.t('startHelp')),
            )
          else
            IconButton(
              key: const Key('quickStartHelp'),
              tooltip: context.l10n.t('startHelp'),
              onPressed: () => _showQuickStartHelp(context, ref),
              icon: const Icon(Icons.help_outline, size: 18),
            ),
        // 刷新使用中性细描边，窄窗口保留图标与完整 Tooltip。
        Tooltip(
          message: context.l10n.t('refreshDevices'),
          child: OutlinedButton(
            key: const Key('deviceRefreshButton'),
            onPressed: () async {
              await _refreshDevices(context, ref);
              if (context.mounted) refreshVisibleDeviceScreenPreviews(ref);
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: scheme.onSurface,
              backgroundColor: scheme.surface,
              side: BorderSide(
                color: scheme.outlineVariant,
                width: AppThemeSizes.borderWidth,
              ),
              shape: const RoundedRectangleBorder(
                borderRadius: AppThemeSizes.radiusLarge,
              ),
              minimumSize: const Size(36, 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 9 : 12,
                vertical: 8,
              ),
              textStyle: const TextStyle(fontSize: 13),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(LucideIcons.refreshCw, size: 17),
                if (!compact) ...[
                  const SizedBox(width: 7),
                  Text(context.l10n.t('refresh')),
                ],
              ],
            ),
          ),
        ),
        DeviceConnectionMenu(
          showLabel: showConnectionLabel,
          onSelected: (action) {
            switch (action) {
              case 'tcp':
                _showConnectDeviceDialog(context, ref);
              case 'pair':
                showDialog<void>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) => const _DeviceWirelessConnectionDialog(),
                );
              case 'share':
                showDialog<void>(
                  context: context,
                  builder: (_) => const DeviceShareDialog(),
                );
            }
          },
        ),
      ],
    );
  }
}

class _DashboardHomeContent extends ConsumerWidget {
  const _DashboardHomeContent();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ColoredBox(color: Theme.of(context).appColors.sunkenSurface,
      child: const _DeviceListPanel());
  }
}
