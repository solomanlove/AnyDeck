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
    final baseTheme = Theme.of(context);
    return Theme(
      data: selectedTool == -1 ? buildDeviceWorkspaceTheme(baseTheme) : baseTheme,
      child: Builder(
        builder: (context) => _buildWorkspace(context, selectedTool, baseTheme),
      ),
    );
  }

  Widget _buildWorkspace(
    BuildContext context,
    int selectedTool,
    ThemeData navigationTheme,
  ) {
    final theme = Theme.of(context);

    final navigation = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 侧栏沿用原应用主题，设备页中性底色只用于右侧工作区。
        Theme(
          data: navigationTheme,
          child: _PrimaryRail(
            selectedDevice: selectedDevice,
            isAirplayReceiverRunning: isAirplayReceiverRunning,
          ),
        ),
        // 独立分隔线不被工作区子页面背景遮住。
        VerticalDivider(
          key: const Key('dashboardNavigationDivider'),
          width: AppThemeSizes.borderWidth,
          thickness: AppThemeSizes.borderWidth,
          color: theme.colorScheme.outlineVariant,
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
    final workspace = DesktopWorkspaceSurface(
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
    );
    final chrome = DesktopChromePolicy.current;
    if (!chrome.usesMacChrome) {
      return Row(children: [navigation, Expanded(child: workspace)]);
    }

    return Consumer(
      builder: (context, ref, _) {
        final visible = ref.watch(sidebarVisibleProvider);
        final reserveTop = !hasDeviceHeader &&
            (!visible || PrimaryRail.usesNarrowRail(context));
        const duration = Duration(milliseconds: 200);
        return Stack(
          fit: StackFit.expand,
          children: [
            Row(
              children: [
                // 保留导航的完整布局宽度，只裁剪可见部分和分隔线。
                TweenAnimationBuilder<double>(
                  duration: duration,
                  curve: Curves.easeInOut,
                  tween: Tween(end: visible ? 1.0 : 0.0),
                  builder: (context, factor, child) => ClipRect(
                    child: Align(
                      alignment: Alignment.centerRight,
                      widthFactor: factor,
                      child: Offstage(offstage: factor == 0, child: child),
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
                      // 设备管理标题栏自带拖动区，其他页面单独预留窗口控件空间。
                      AnimatedContainer(
                        duration: duration,
                        curve: Curves.easeInOut,
                        height: reserveTop ? chrome.sidebarTopInset : 0,
                        color: theme.colorScheme.surface,
                        child: const DragToMoveArea(child: SizedBox.expand()),
                      ),
                      Expanded(child: workspace),
                    ],
                  ),
                ),
              ],
            ),
            Positioned(
              left: chrome.toolbarLeadingInset,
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
        // 每帧按工作区实际起点避让红绿灯和侧栏按钮，标题只横向移动。
        final workspaceLeft = windowWidth - constraints.maxWidth;
        final controlsEnd =
            chrome.toolbarLeadingInset + DashboardSidebarToggleButton.extent;
        final leading = chrome.usesMacChrome
            ? max(28.0, controlsEnd + 16 - workspaceLeft)
            : 28.0;
        final padding = stackControls
            ? const EdgeInsets.fromLTRB(10, 32, 10, 12)
            : EdgeInsets.only(left: leading, right: 28);
        // 先折叠刷新文案，空间更小时连接入口也以图标和 Tooltip 提供。
        final available = constraints.maxWidth - padding.horizontal;
        final scale = labelSize / 13;
        return _buildHeader(
          context,
          ref,
          padding: padding,
          compact: chrome.usesMacChrome ? available < 480 * scale : stackControls,
          showConnectionLabel: chrome.usesMacChrome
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
