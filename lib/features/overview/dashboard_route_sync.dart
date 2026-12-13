part of '../dashboard_screen.dart';

/// 将 URI 恢复为现有 Dashboard Provider 状态，迁移期保持业务组件无需重复持有导航逻辑。
extension _DashboardRouteSync on _DashboardScreenState {
  void _scheduleDashboardRouteSync() {
    if (widget.route == null || _routeSyncScheduled) return;
    _routeSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _routeSyncScheduled = false;
      if (!mounted) return;
      _applyDashboardRoute(widget.route!);
    });
  }

  void _applyDashboardRoute(DashboardRouteState route) {
    if (route.isGlobal) {
      _resolvedRouteDeviceId = null;
      if (route.kind == DashboardRouteKind.devices ||
          route.kind == DashboardRouteKind.emulators ||
          route.kind == DashboardRouteKind.receivers ||
          route.kind == DashboardRouteKind.harmonyShare ||
          route.kind == DashboardRouteKind.systemVersions) {
        ref.read(userClearedDeviceSelectionProvider.notifier).state = true;
        if (ref.read(selectedDeviceProvider) != null) {
          ref.read(selectedDeviceProvider.notifier).clear();
        }
      }
      if (ref.read(selectedToolTabProvider) != route.tabIndex) {
        ref.read(selectedToolTabProvider.notifier).select(route.tabIndex);
      }
      return;
    }

    final deviceId = route.deviceId;
    if (deviceId == null) return;
    final registry = ref.read(deviceRegistryProvider);
    RegisteredDevice? matched;
    for (final device in registry) {
      if (device.id == deviceId ||
          device.serial == deviceId ||
          device.connections.contains(deviceId)) {
        matched = device;
        break;
      }
    }
    if (matched == null) {
      if (_resolvedRouteDeviceId == deviceId) {
        _resolvedRouteDeviceId = null;
        context.goNamed(AppRouteNames.devices);
      }
      return;
    }
    _resolvedRouteDeviceId = deviceId;

    ref.read(userClearedDeviceSelectionProvider.notifier).state = false;
    final selected = ref.read(selectedDeviceProvider);
    final device = matched.toDiscoveredDevice;
    final tabs = ref.read(deviceTabsProvider(deviceTabPlatform(device)));
    // 在挂载目标页之前校验平台与在线能力。重连后退出临时离线概览。
    final reconnected =
        selected != null &&
        selected.id == device.id &&
        !selected.isOnline &&
        device.isOnline;
    if (!tabs.canOpen(route.tabIndex, online: device.isOnline) ||
        reconnected && route.tabIndex == 0 && tabs.hidden.contains(0)) {
      _goToDeviceTool(device.id, tabs.firstAvailable(online: device.isOnline));
      return;
    }
    if (selected == null || selected.id != device.id) {
      ref.read(selectedDeviceProvider.notifier).select(device);
    }
    if (ref.read(selectedToolTabProvider) != route.tabIndex) {
      ref.read(selectedToolTabProvider.notifier).select(route.tabIndex);
    }
    if (ref.read(selectedAppPackageProvider) != route.packageName) {
      ref.read(selectedAppPackageProvider.notifier).state = route.packageName;
    }
  }

  /// 只在当前项被主动隐藏时切换，拖动、显示和编辑其他平台不打断当前页面。
  void _listenForHiddenDeviceTab(DiscoveredDevice device) {
    ref.listen(deviceTabsProvider(deviceTabPlatform(device)), (before, after) {
      final active = ref.read(selectedToolTabProvider);
      if (!after.hidden.contains(active) ||
          before == null ||
          before.hidden.contains(active)) {
        return;
      }
      final target = after.firstAvailable(online: device.isOnline);
      if (target == active) return;
      if (widget.route == null) {
        ref.read(selectedToolTabProvider.notifier).select(target);
      } else {
        _goToDeviceTool(device.id, target);
      }
    });
  }

  void _goToDeviceTool(String deviceId, int tabIndex) {
    context.goNamed(
      AppRouteNames.deviceTool,
      pathParameters: {
        'deviceId': deviceId,
        'tool': toolSlugForTabIndex(tabIndex),
      },
    );
  }
}
