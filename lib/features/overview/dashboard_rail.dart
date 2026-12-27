part of '../dashboard_screen.dart';

/// 将主导航放入主窗口左侧，按窗口宽度切换图文和图标模式。
///
/// [selectedDevice] 为空时显示全局入口，有设备时显示对应平台的工具。
/// [isAirplayReceiverRunning] 与 DLNA 运行状态共同决定投屏接收标记。
class PrimaryRail extends StatelessWidget {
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

  @override
  Widget build(BuildContext context) => _DashboardNavigation(
    selectedDevice: selectedDevice,
    isAirplayReceiverRunning: isAirplayReceiverRunning,
  );
}

/// 侧栏和顶部导航共用同一份入口、设备可用性、服务状态和路由回调。
class _DashboardNavigation extends ConsumerWidget {
  const _DashboardNavigation({
    required this.selectedDevice,
    required this.isAirplayReceiverRunning,
    this.isTop = false,
  });

  final DiscoveredDevice? selectedDevice;
  final bool isAirplayReceiverRunning;
  final bool isTop;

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
    const bottomButtonsSlotHeight =
        _RailButton.footerSlotHeight * _DashboardRailFooter.itemCount;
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
      final onlineCount = ref.watch(onlineDeviceCountProvider);
      tools = [
        _RailToolItem(
          tabIndex: -1,
          icon: Icons.devices,
          label: context.l10n.t('devices'),
          count: onlineCount,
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

    // 只监听当前直接显示的服务入口，运行圆点与路由选中态互相独立。
    Widget globalButton(_RailToolItem tool, bool isNarrow, double? topWidth) {
      final selected = selectedTool == tool.tabIndex;
      void select() => handleTap(tool.tabIndex);
      if (tool.tabIndex == -2) {
        return _EmulatorRailButton(
          icon: tool.icon,
          selected: selected,
          tooltip: tool.label,
          isNarrow: isNarrow,
          topWidth: topWidth,
          onPressed: select,
        );
      }

      Widget button({bool running = false}) => _RailButton(
        icon: tool.icon,
        selected: selected,
        count: tool.count,
        statusColor: running ? theme.colorScheme.primary : null,
        tooltip: tool.label,
        isNarrow: isNarrow,
        topWidth: topWidth,
        onPressed: select,
      );

      if (tool.tabIndex == -3) {
        final service = DlnaRendererService.instance;
        return ListenableBuilder(
          listenable: service,
          builder: (context, _) => button(
            running: isAirplayReceiverRunning || service.isRunning,
          ),
        );
      }
      if (AnyDeckBuildFeatures.shareCore && tool.tabIndex == -4) {
        return Consumer(
          builder: (context, ref, _) {
            final service = ref.watch(harmonyShareServiceProvider);
            return ListenableBuilder(
              listenable: service,
              builder: (context, _) => button(
                // 发现就绪或正在收发时标记运行，不把启用意愿当作启动成功。
                running: service.enabled &&
                    service.error == null &&
                    (service.scanning || service.busy),
              ),
            );
          },
        );
      }
      return button();
    }

    List<Widget> buildTools(
      List<_RailToolItem> visibleTools,
      bool renderNarrow, {
      Map<int, double>? topWidths,
    }) => [
      if (layout != null)
        _deviceTools(
          context,
          ref,
          layout,
          visibleTools,
          renderNarrow,
          selectedTool,
          isToolEnabled,
          handleTap,
          topWidths: topWidths,
        )
      else
        for (final tool in visibleTools)
          globalButton(tool, renderNarrow, topWidths?[tool.tabIndex]),
    ];

    if (isTop) {
      return _DashboardTopNavigation(
        tools: tools,
        layout: layout,
        selectedTool: selectedTool,
        isToolEnabled: isToolEnabled,
        onSelected: handleTap,
        buildTools: (items, widths) => buildTools(items, true, topWidths: widths),
      );
    }

    final registeredDevices = ref.watch(deviceRegistryProvider);
    final railWidth = PrimaryRail.usesNarrowRail(context) ? 76.0 : 180.0;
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
                ...buildTools(visibleTools, renderNarrow),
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

  /// 顶部设备标签拖动窗口，仅侧栏可拖动排序。
  Widget _deviceTools(
    BuildContext context,
    WidgetRef ref,
    DeviceTabLayout layout,
    List<_RailToolItem> tools,
    bool isNarrow,
    int selectedTool,
    bool Function(int) isEnabled,
    ValueChanged<int> onSelected, {
    Map<int, double>? topWidths,
  }) {
    Widget button(_RailToolItem tool) {
      final id = tool.tabIndex;
      return GestureDetector(
        key: isTop ? ValueKey('rail-tab-$id') : null,
        onPanStart: isTop ? (_) => windowManager.startDragging() : null,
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
          topWidth: topWidths?[id],
          onPressed: isEnabled(id) ? () => onSelected(id) : null,
        ),
      );
    }

    if (isTop) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: tools.map(button).toList(),
      );
    }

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
      itemBuilder: (_, index) => ReorderableDragStartListener(
        key: ValueKey('rail-tab-${tools[index].tabIndex}'),
        index: index,
        enabled: tools.length > 1,
        child: button(tools[index]),
      ),
    );
  }
}
