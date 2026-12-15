part of '../dashboard_screen.dart';

/// 设备列表面板入口，只保留排序状态，具体 UI 拆到 extension 中维护。
class _DeviceListPanel extends ConsumerStatefulWidget {
  const _DeviceListPanel();

  @override
  ConsumerState<_DeviceListPanel> createState() => _DeviceListPanelState();
}

class _DeviceListPanelState extends ConsumerState<_DeviceListPanel> {
  final _searchController = TextEditingController();
  String _query = '';
  DeviceStatusFilter _filter = DeviceStatusFilter.online;
  String? _groupId;
  DeviceViewMode _viewMode = DeviceViewMode.wall;
  bool _batchMode = false;
  bool _batchActionRunning = false;
  String _sortColumn = 'id';
  bool _sortAscending = true;
  String? _contextDeviceId;
  bool _deviceContextMenuOpen = false;
  bool _deviceQuickActionRunning = false;

  /// 右键选中只更新行高亮，不切换主窗口 Route 或改变批量勾选。
  void _selectContextDevice(String deviceId) =>
      setState(() => _contextDeviceId = deviceId);

  void _setDeviceQuickActionRunning(bool running) =>
      setState(() => _deviceQuickActionRunning = running);

  /// 批量异步操作结束后仅在页面仍挂载时刷新按钮状态。
  void _setBatchActionRunning(bool running) {
    if (mounted) setState(() => _batchActionRunning = running);
  }

  void _changeQuery(String value) => setState(() => _query = value);
  void _changeFilter(DeviceStatusFilter value) =>
      setState(() => _filter = value);
  void _changeGroup(String? value) => setState(() => _groupId = value);
  void _changeViewMode(DeviceViewMode value) =>
      setState(() => _viewMode = value);

  /// 空结果清除搜索、状态与分组筛选，保留当前布局和批量选择。
  void _resetDeviceFilters() {
    _searchController.clear();
    setState(() {
      _query = '';
      _filter = DeviceStatusFilter.all;
      _groupId = null;
    });
  }

  /// 仅补全已保存成员的物理身份；后台失败保留旧数据，后续刷新可重试。
  void _synchronizeDeviceGroups(List<RegisteredDevice> devices) {
    unawaited(
      ref.read(deviceGroupsProvider.notifier)
          .synchronizeDevices(devices).catchError((Object _) {}),
    );
  }

  /// 退出管理时清除注册表勾选，切换视图和筛选则保留选择。
  void _changeBatchMode(bool value) {
    if (!value) {
      final registry = ref.read(deviceRegistryProvider.notifier);
      for (final device in ref.read(deviceRegistryProvider)) {
        if (device.isChecked) registry.toggleCheck(device.id);
      }
    }
    setState(() => _batchMode = value);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _toggleSort(String column) {
    setState(() {
      if (_sortColumn == column) {
        _sortAscending = !_sortAscending;
      } else {
        _sortColumn = column;
        _sortAscending = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) => _buildDeviceListPanel(context);
}

/// 复用设备页的配对、刷新和设备菜单动作，手动教程不改变首次引导进度。
void _showQuickStartPairing(BuildContext context, TargetPlatformType platform) {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _DeviceWirelessConnectionDialog(
      harmony: platform == TargetPlatformType.harmony,
    ),
  );
}

void _showQuickStartHelp(BuildContext context, WidgetRef ref) {
  showDialog<void>(
    context: context,
    builder: (dialog) => Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: SizedBox(
        width: 600,
        child: SingleChildScrollView(
          child: QuickStartGuide(
            onClose: () => Navigator.pop(dialog),
            onRefresh: (_) => _refreshDevices(dialog, ref),
            onWireless: (platform) => _showQuickStartPairing(dialog, platform),
          ),
        ),
      ),
    ),
  );
}

extension _QuickStartPanel on _DeviceListPanelState {
  Widget _guide(RegisteredDevice? waiting, Object? error) {
    return Center(
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: QuickStartGuide(
            key: const Key('deviceQuickStart'),
            waiting: waiting,
            error: error,
            onClose: ref.read(quickStartProvider.notifier).dismiss,
            onWireless: (platform) => _showQuickStartPairing(context, platform),
            onRefresh: (platform) async {
              if (waiting != null && waiting.status == 'offline' &&
                  QuickStartState.platformOf(waiting) == platform &&
                  (waiting.isNetwork || waiting.wifiIp != null) && !waiting.isIos) {
                await _openWorkspaceDevice(context, waiting, null);
              } else {
                await _refreshDevices(context, ref);
              }
            },
          ),
        ),
      ),
    );
  }

  Widget _recommend(RegisteredDevice device, String name, AirPlaySessionData? session) {
    final tabs = ref.watch(deviceTabsProvider(deviceTabPlatform(device.toDiscoveredDevice)));
    final dismiss = ref.read(quickStartProvider.notifier).dismiss;
    final actions = [
      for (final action in const [
        DeviceContextAction.overview,
        DeviceContextAction.mirror,
        DeviceContextAction.files,
        DeviceContextAction.apps,
      ])
        if ((action.toolSlug == null ||
                tabs.visible.contains(tabIndexForToolSlug(action.toolSlug!))) &&
            action.isEnabledFor(device, hasAirPlaySession: session != null))
          action,
    ];
    return QuickStartActions(
      name: name,
      actions: actions,
      onClose: dismiss,
      onAction: (action) async {
        if (_deviceQuickActionRunning) return;
        final current = ref.read(deviceRegistryProvider)
            .where((d) => d.id == device.id && d.isOnline).firstOrNull;
        if (current == null ||
            !action.isEnabledFor(current, hasAirPlaySession: session != null)) {
          return;
        }
        dismiss();
        _setDeviceQuickActionRunning(true);
        try {
          await _runDeviceContextAction(context, action, current, session);
        } catch (error) {
          if (mounted) _showSnack(context, '$error', isError: true);
        } finally {
          if (mounted) _setDeviceQuickActionRunning(false);
        }
      },
    );
  }
}
