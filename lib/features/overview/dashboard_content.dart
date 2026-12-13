part of '../dashboard_screen.dart';

/// 主窗口内容与全局页面编排，控制台的布局由外层 Shell 独立管理。
extension _DashboardContent on _DashboardScreenState {
  Widget _buildDashboardContent(BuildContext context) {
    final selectedDevice = ref.watch(selectedDeviceProvider);
    final sessions = ref.watch(scrcpySessionsProvider);
    final registeredDevices = ref.watch(deviceRegistryProvider);
    final lastActiveDevice = ref.watch(lastActiveDeviceProvider);
    final settings = ref.watch(appSettingsProvider);
    _scheduleDashboardRouteSync();

    var effectiveSelectedDevice = selectedDevice;
    String appBarTitle = context.l10n.t('appTitle');
    if (selectedDevice != null) {
      final matchedDevice = registeredDevices.firstWhere(
        (d) =>
            d.id == selectedDevice.id ||
            (d.serial != null &&
                d.serial!.isNotEmpty &&
                d.serial == selectedDevice.id) ||
            (selectedDevice.id.length > d.id.length &&
                selectedDevice.id.endsWith(d.id)),
        orElse: () => RegisteredDevice(
          id: selectedDevice.id,
          status: selectedDevice.status,
          model: selectedDevice.model,
          product: selectedDevice.product,
          transportId: selectedDevice.transportId,
          isOnline: selectedDevice.isOnline,
          serial: selectedDevice.id,
          isIos: selectedDevice.isIos,
          isHarmony: selectedDevice.isHarmony,
          iosConnectionTypes: selectedDevice.iosConnectionTypes,
        ),
      );
      effectiveSelectedDevice = matchedDevice.toDiscoveredDevice;
      appBarTitle = matchedDevice.displayName;

      if (_hasDeviceSnapshotChanged(selectedDevice, effectiveSelectedDevice)) {
        final syncedDevice = effectiveSelectedDevice;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final current = ref.read(selectedDeviceProvider);
          if (current != null &&
              current.id == selectedDevice.id &&
              _hasDeviceSnapshotChanged(current, syncedDevice)) {
            ref.read(selectedDeviceProvider.notifier).select(syncedDevice);
          }
        });
      }
    }

    if (effectiveSelectedDevice != null) {
      final device = effectiveSelectedDevice;
      _listenForHiddenDeviceTab(device);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final current = ref.read(lastActiveDeviceProvider);
        if (_hasDeviceSnapshotChanged(device, current)) {
          ref.read(lastActiveDeviceProvider.notifier).state = device;
        }
      });
    }

    final selectedTool = ref.watch(selectedToolTabProvider);
    final workspace = _WorkspacePanel(
      selectedDevice: effectiveSelectedDevice ?? lastActiveDevice,
      sessions: sessions,
    );

    final int stackIndex;
    if (selectedTool == 12) {
      stackIndex = 2;
    } else if (selectedTool == 13) {
      stackIndex = 3;
      _hasVisitedWanAndroid = true;
    } else if (selectedTool == 14) {
      stackIndex = 4;
    } else if (selectedTool == -2) {
      stackIndex = 5;
    } else if (selectedTool == -3) {
      stackIndex = 6;
    } else if (selectedTool == -4) {
      stackIndex = 7;
    } else if (selectedTool == -5) {
      stackIndex = 8;
    } else if (selectedTool == -1 || effectiveSelectedDevice == null) {
      stackIndex = 0;
    } else {
      stackIndex = 1;
    }

    return MainWindowCloseShortcut(
        showWindowKey: settings.showWindowShortcutKey,
        showWindowShortcut: settings.mainWindowBinding,
        onQuit: _handleQuitShortcut,
        onOpenSettings: () => context.goNamed(AppRouteNames.settings),
        child: Scaffold(
          body: _WechatStyleShell(
            title: appBarTitle,
            selectedDevice: effectiveSelectedDevice,
            isAirplayReceiverRunning: _isAirplayReceiverRunning,
            child: IndexedStack(
              index: stackIndex,
              children: [
                HomeUpdatePrompt(
                  active: stackIndex == 0,
                  automaticUpdates: settings.automaticUpdates,
                  canPresent: _startupPromptsFinished,
                  controller: ref.watch(appUpdateControllerProvider),
                  showUpdate: () => showDialog<void>(
                    context: context,
                    builder: (_) => DashboardUpdateDialog(
                      controller: ref.read(appUpdateControllerProvider),
                      quit: _exitApp,
                      openUri: ref.read(hostPlatformServiceProvider).openWebUri,
                      fromHome: true,
                    ),
                  ),
                  child: const _DashboardHomeContent(),
                ),
                workspace,
                _SettingsTab(quit: _exitApp),
                if (_hasVisitedWanAndroid)
                  InAppWebViewWidget(
                    initialUrl:
                        'https://solomanlove.github.io/AnyDeckWeb/help.html',
                    title: context.l10n.t('wanAndroid'),
                  )
                else
                  const SizedBox.shrink(),
                const McpDashboardTab(),
                // 复用完整模拟器列表布局，仅访问时加载，避免后台扫描。
                if (selectedTool == -2)
                  const EmulatorListPanel(isFullPage: true)
                else
                  const SizedBox.shrink(),
                if (selectedTool == -3)
                  const ReceiverDashboardTab()
                else
                  const SizedBox.shrink(),
                if (AnyDeckBuildFeatures.shareCore && selectedTool == -4)
                  HarmonyShareDashboardTab(
                    localName: settings.harmonyShareLocalName,
                  )
                else
                  const SizedBox.shrink(),
                if (selectedTool == -5)
                  const SystemVersionsPage()
                else
                  const SizedBox.shrink(),
              ],
            ),
          ),
        ),
    );
  }

  /// 平台变化也要同步，避免短暂缺失的设备快照套用其他系统的标签布局。
  bool _hasDeviceSnapshotChanged(DiscoveredDevice left, DiscoveredDevice? right) {
    return right == null ||
        left.id != right.id ||
        left.isIos != right.isIos ||
        left.isHarmony != right.isHarmony ||
        left.status != right.status ||
        left.model != right.model ||
        left.product != right.product ||
        left.transportId != right.transportId;
  }
}
