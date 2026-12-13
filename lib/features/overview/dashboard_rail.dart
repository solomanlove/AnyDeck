part of '../dashboard_screen.dart';

typedef _PrimaryRail = PrimaryRail;

class PrimaryRail extends ConsumerWidget {
  const PrimaryRail({
    super.key,
    required this.selectedDevice,
    this.isAirplayReceiverRunning = false,
  });

  final DiscoveredDevice? selectedDevice;
  final bool isAirplayReceiverRunning;

  // 主窗口标题区和导航共享同一个响应式断点。
  static bool usesNarrowRail(BuildContext context) =>
      MediaQuery.sizeOf(context).width < 1000;

  static double get _topSpacing => DesktopChromePolicy.current.sidebarTopInset;
  static const double _fullLogoToolGap = 10;
  static const double _compactLogoToolGap = 6;
  static const double _bottomSpacing = 18;

  int _visibleToolCount({
    required double railHeight,
    required int toolCount,
    required bool isNarrow,
    required bool hasOverflow,
  }) {
    // 按各按钮的实际占位预留底部工具和「更多功能」的空间。
    final double toolSlotHeight = isNarrow ? 54.0 : 48.0;
    const bottomButtonsSlotHeight = _RailButton.footerSlotHeight * 4;
    final double identityHeight = isNarrow ? _RailIdentity.narrowExtent : 38.0;
    final double logoToolGap = isNarrow
        ? (hasOverflow ? _compactLogoToolGap : _fullLogoToolGap)
        : 12.0;

    final availableHeight =
        railHeight -
        _topSpacing -
        identityHeight -
        logoToolGap -
        bottomButtonsSlotHeight -
        _bottomSpacing;

    if (!hasOverflow) {
      return (availableHeight ~/ toolSlotHeight).clamp(0, toolCount);
    }
    final remainingHeight = availableHeight - _RailMoreButton.slotHeight;
    return (remainingHeight ~/ toolSlotHeight).clamp(0, toolCount - 1);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedTool = ref.watch(selectedToolTabProvider);
    final registeredDevices = ref.watch(deviceRegistryProvider);

    // 响应式判断：窗口宽度小于1000为窄屏，仅显示Icon；大于等于1000为宽屏，显示Icon+文字
    final bool isNarrow = usesNarrowRail(context);
    final double railWidth = isNarrow ? 76.0 : 180.0;

    final hasSelectedDevice = selectedDevice != null &&
        selectedTool != -1 &&
        selectedTool != -2 &&
        selectedTool != -3 &&
        selectedTool != -4 &&
        selectedTool != -5;
    final layout = hasSelectedDevice
        ? ref.watch(deviceTabsProvider(deviceTabPlatform(selectedDevice!)))
        : null;
    bool isToolEnabled(int id) =>
        layout == null || layout.canOpen(id, online: selectedDevice!.isOnline);

    final List<_RailToolItem> tools;
    if (layout == null) {
      // 未选择手机时保留固定的全局导航。
      tools = [
        _RailToolItem(
          tabIndex: -1,
          icon: Icons.devices,
          label: context.l10n.t('devices'),
        ),
        _RailToolItem(
          tabIndex: -2,
          icon: CupertinoIcons.device_desktop,
          label: context.l10n.t('emulators'),
        ),
        _RailToolItem(
          tabIndex: -3,
          icon: Icons.cast_connected_rounded,
          label: context.l10n.t('receiverCenter'),
        ),
        if (AnyDeckBuildFeatures.shareCore)
          _RailToolItem(
            tabIndex: -4,
            icon: Icons.share_rounded,
            label: context.l10n.t('harmonyShareTitle'),
          ),
        _RailToolItem(
          tabIndex: -5,
          icon: Icons.layers_outlined,
          label: context.l10n.t('systemVersions'),
        ),
      ];
    } else {
      // 只对已显示项计算高度和溢出菜单，始终使用稳定编号进行导航。
      tools = layout.visible.map((id) {
        final info = deviceTabInfo(context, layout.platform, id);
        return _RailToolItem(tabIndex: id, icon: info.icon, label: info.label);
      }).toList();
    }

    void handleTap(int tabIndex) {
      if (tabIndex == -1) {
        context.goNamed(AppRouteNames.devices);
        return;
      }
      if (tabIndex == -2) {
        context.goNamed(AppRouteNames.emulators);
        return;
      }
      if (tabIndex == -3) {
        context.goNamed(AppRouteNames.receivers);
        return;
      }
      if (tabIndex == -4) {
        context.goNamed(AppRouteNames.harmonyShare);
        return;
      }
      if (tabIndex == -5) {
        context.goNamed(AppRouteNames.systemVersions);
        return;
      }
      final device = selectedDevice;
      if (device != null) {
        context.goNamed(
          AppRouteNames.deviceTool,
          pathParameters: {
            'deviceId': device.id,
            'tool': toolSlugForTabIndex(tabIndex),
          },
        );
      }
    }

    final theme = Theme.of(context);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeInOut,
      width: railWidth,
      decoration: BoxDecoration(
        color: theme.navigationSurface,
      ),
      child: ClipRect(
        child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final bool renderNarrow = constraints.maxWidth < 130;
            // 返回入口固定在身份区上方，工具折叠时先预留其高度。
            final toolAreaHeight = constraints.maxHeight -
                (hasSelectedDevice ? _RailBackToDevices.slotHeight : 0);
            int visibleToolCount = _visibleToolCount(
              railHeight: toolAreaHeight,
              toolCount: tools.length,
              isNarrow: renderNarrow,
              hasOverflow: false,
            );
            if (visibleToolCount < tools.length) {
              visibleToolCount = _visibleToolCount(
                railHeight: toolAreaHeight,
                toolCount: tools.length,
                isNarrow: renderNarrow,
                hasOverflow: true,
              );
            }
            // 最矮窗口也保留一个直接入口，底部操作仍可滚动访问。
            if (layout != null && visibleToolCount == 0) visibleToolCount = 1;
            final visibleTools = tools.take(visibleToolCount).toList();
            final globalTools = layout == null
                ? visibleTools
                : const <_RailToolItem>[];
            final overflowTools = tools.skip(visibleToolCount).toList();
            final hasOverflowTools = overflowTools.isNotEmpty;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DragToMoveArea(child: SizedBox(height: _topSpacing)),
                if (layout != null)
                  _RailBackToDevices(
                    onManage: () => showDeviceTabDialog(context, layout.platform),
                    isNarrow: renderNarrow,
                    onPressed: () => handleTap(-1),
                  ),
                DragToMoveArea(
                  child: Container(
                    color: Colors.transparent,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GestureDetector(
                          onTap: () => handleTap(-1),
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: _RailIdentity(
                              selectedDevice: hasSelectedDevice ? selectedDevice : null,
                              registeredDevices: registeredDevices,
                              isNarrow: renderNarrow,
                            ),
                          ),
                        ),
                        SizedBox(
                          height: renderNarrow
                              ? (hasOverflowTools
                                    ? _compactLogoToolGap
                                    : _fullLogoToolGap)
                              : 12.0,
                        ),
                      ],
                    ),
                  ),
                ),
                if (layout != null && visibleTools.isNotEmpty)
                  _deviceTools(
                    context,
                    ref,
                    layout,
                    visibleTools,
                    renderNarrow,
                    selectedTool,
                    isToolEnabled,
                    handleTap,
                  ),
                for (final tool in globalTools)
                  if (tool.tabIndex == -2)
                    _EmulatorRailButton(
                      icon: tool.icon,
                      selected: selectedTool == tool.tabIndex,
                      tooltip: tool.label,
                      isNarrow: renderNarrow,
                      onPressed: () => handleTap(tool.tabIndex),
                    )
                  else if (tool.tabIndex == -3)
                    ListenableBuilder(
                      listenable: DlnaRendererService.instance,
                      builder: (context, _) {
                        final isRunning = isAirplayReceiverRunning ||
                            DlnaRendererService.instance.isRunning;
                        return _RailButton(
                          icon: tool.icon,
                          selected: selectedTool == tool.tabIndex,
                          statusColor:
                              isRunning ? theme.colorScheme.primary : null,
                          tooltip: tool.label,
                          isNarrow: renderNarrow,
                          onPressed: () => handleTap(tool.tabIndex),
                        );
                      },
                    )
                  else if (AnyDeckBuildFeatures.shareCore && tool.tabIndex == -4)
                    ListenableBuilder(
                      listenable: ref.watch(harmonyShareServiceProvider),
                      builder: (context, _) {
                        final service = ref.read(harmonyShareServiceProvider);
                        // 发现就绪或正在收发时标记运行，不把启用意愿当作启动成功。
                        final isRunning = service.enabled &&
                            service.error == null &&
                            (service.scanning || service.busy);
                        return _RailButton(
                          icon: tool.icon,
                          selected: selectedTool == tool.tabIndex,
                          statusColor:
                              isRunning ? theme.colorScheme.primary : null,
                          tooltip: tool.label,
                          isNarrow: renderNarrow,
                          onPressed: () => handleTap(tool.tabIndex),
                        );
                      },
                    )
                  else
                    _RailButton(
                      icon: tool.icon,
                      selected: selectedTool == tool.tabIndex,
                      tooltip: tool.label,
                      isNarrow: renderNarrow,
                      onPressed: () => handleTap(tool.tabIndex),
                    ),
                if (hasOverflowTools)
                  _RailMoreButton(
                    tools: overflowTools,
                    hasSelectedDevice: hasSelectedDevice,
                    selectedTool: selectedTool,
                    isToolEnabled: isToolEnabled,
                    onSelected: handleTap,
                    isNarrow: renderNarrow,
                  ),
                // 矮窗口允许滚动底部工具，返回入口始终留在顶部。
                Expanded(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: SingleChildScrollView(
                      primary: false,
                      reverse: hasSelectedDevice,
                      child: _DashboardRailFooter(isNarrow: renderNarrow),
                    ),
                  ),
                ),
                const SizedBox(height: _bottomSpacing),
              ],
            );
          },
        ),
      ),
  ),
);
  }

  /// 拖动只作用于可见的设备工具，返回、设备身份和固定底栏不参与排序。
  Widget _deviceTools(
    BuildContext context,
    WidgetRef ref,
    DeviceTabLayout layout,
    List<_RailToolItem> tools,
    bool isNarrow,
    int selectedTool,
    bool Function(int) isEnabled,
    ValueChanged<int> onSelected,
  ) {
    return ReorderableListView.builder(
      key: ValueKey('rail-tabs-${layout.platform.id}'),
      primary: false,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      proxyDecorator: deviceTabDragProxy,
      itemCount: tools.length,
      onReorderItem: (from, to) {
        final controller = ref.read(
          deviceTabsProvider(layout.platform).notifier,
        );
        saveDeviceTabs(
          context,
          controller.reorder(from, to, visibleOnly: true),
        );
      },
      itemBuilder: (_, index) {
        final tool = tools[index];
        final id = tool.tabIndex;
        return ReorderableDragStartListener(
          key: ValueKey('rail-tab-$id'),
          index: index,
          enabled: tools.length > 1,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onSecondaryTapUp: (details) => showDeviceTabMenu(
              context,
              ref,
              layout,
              id,
              details.globalPosition,
            ),
            child: _RailButton(
              icon: tool.icon,
              selected: selectedTool == id,
              tooltip: tool.label,
              isNarrow: isNarrow,
              onPressed: isEnabled(id) ? () => onSelected(id) : null,
            ),
          ),
        );
      },
    );
  }
}
