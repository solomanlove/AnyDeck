part of '../dashboard_screen.dart';

/// 设备列表右键入口：复用平台能力策略，执行前重新解析当前设备快照。
extension _DeviceListContextMenu on _DeviceListPanelState {
  Future<void> _showDeviceContextMenu(
    BuildContext context,
    RegisteredDevice device,
    Offset position, {
    AirPlaySessionData? airplaySession,
  }) async {
    if (_deviceContextMenuOpen || _deviceQuickActionRunning) return;
    _selectContextDevice(device.id);
    final overlayState = Navigator.of(context, rootNavigator: true).overlay;
    final overlay = overlayState?.context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final localPosition = overlay.globalToLocal(position);
    final theme = Theme.of(context);
    final reconnecting = ref.read(adbReconnectProvider).contains(reconnectIdentity(device));
    _deviceContextMenuOpen = true;
    try {
      final action = await showMenu<DeviceContextAction>(
        menuPadding: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        context: context,
        useRootNavigator: true,
        position: RelativeRect.fromSize(
          localPosition & Size.zero,
          overlay.size,
        ),
        color: theme.appColors.panelSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: AppThemeSizes.radiusLarge,
          side: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
        items: [
          for (final action in DeviceContextAction.values)
            if (action == DeviceContextAction.record && action.isVisibleFor(device))
              _DeviceRecordingMenuEntry(
                deviceId: device.id,
                onToggle: () {
                  if (mounted) {
                    _runDeviceContextAction(this.context, action, device, null);
                  }
                },
              )
            else if (action.isVisibleFor(
              device,
              hasAirPlaySession: airplaySession != null,
            ))
              PopupMenuItem<DeviceContextAction>(
                value: action,
                enabled: action.isEnabledFor(
                  device,
                  hasAirPlaySession: airplaySession != null,
                ),
                height: 38,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_deviceContextActionIcon(action), size: 16),
                    const SizedBox(width: 8),
                    Flexible(child: Text(context.l10n.t(
                      action == DeviceContextAction.reconnect && reconnecting
                          ? 'adbStopReconnect' : action.labelKey,
                    ))),
                  ],
                ),
              ),
        ],
      );
      if (action == null || !mounted || !context.mounted) return;
      // 菜单打开后设备可能断线、被删除或停止 AirPlay，禁止继续使用旧快照。
      final currentList = mergeAirPlayDevicesIntoList(
        ref.read(deviceRegistryProvider),
        ref.read(airplaySessionProvider),
      );
      final current = currentList.devices
          .where((item) => item.id == device.id)
          .firstOrNull;
      final currentSession = currentList.sessionByDeviceId[device.id];
      if (current == null ||
          !action.isEnabledFor(
            current,
            hasAirPlaySession: currentSession != null,
          )) {
        return;
      }
      _setDeviceQuickActionRunning(true);
      await _runDeviceContextAction(context, action, current, currentSession);
    } catch (error) {
      if (mounted && context.mounted) {
        _showSnack(
          context,
          '${context.l10n.t('error')}: $error',
          isError: true,
        );
      }
    } finally {
      _deviceContextMenuOpen = false;
      if (mounted) _setDeviceQuickActionRunning(false);
    }
  }

  IconData _deviceContextActionIcon(DeviceContextAction action) =>
      switch (action) {
        DeviceContextAction.screenshot => CupertinoIcons.camera,
        DeviceContextAction.record => CupertinoIcons.recordingtape,
        DeviceContextAction.preview => CupertinoIcons.photo,
        DeviceContextAction.mirror => CupertinoIcons.tv,
        DeviceContextAction.airplayGuide => Icons.airplay_rounded,
        DeviceContextAction.overview => CupertinoIcons.info,
        DeviceContextAction.apps => AppNavigationIcons.apps,
        DeviceContextAction.files => AppNavigationIcons.files,
        DeviceContextAction.terminal => AppNavigationIcons.terminal,
        DeviceContextAction.edit => CupertinoIcons.pencil,
        DeviceContextAction.share => Icons.share_outlined,
        DeviceContextAction.wireless => CupertinoIcons.link,
        DeviceContextAction.reconnect => Icons.autorenew,
        DeviceContextAction.leaveShare => Icons.link_off,
        DeviceContextAction.disconnect => CupertinoIcons.bolt_slash,
      };

  /// 墙和列表只订阅录制标识的显隐，计时不会重建卡片或整行。
  bool _watchDeviceRecording(
    BuildContext context,
    WidgetRef ref,
    RegisteredDevice device,
  ) {
    if (!DeviceContextAction.record.isVisibleFor(device)) return false;
    listenScreenRecordingResult(context, ref, device.id);
    return ref.watch(
      screenRecordProvider(device.id).select((state) => state.isCapturing),
    );
  }
}

/// 录屏项留在已展开的菜单内，可以看着计时再次点击停止。
class _DeviceRecordingMenuEntry extends PopupMenuEntry<DeviceContextAction> {
  const _DeviceRecordingMenuEntry({
    required this.deviceId,
    required this.onToggle,
  });

  final String deviceId;
  final VoidCallback onToggle;

  @override
  double get height => 38;

  @override
  bool represents(DeviceContextAction? value) =>
      value == DeviceContextAction.record;

  @override
  State<_DeviceRecordingMenuEntry> createState() =>
      _DeviceRecordingMenuEntryState();
}

class _DeviceRecordingMenuEntryState extends State<_DeviceRecordingMenuEntry> {
  @override
  Widget build(BuildContext context) => Consumer(
    builder: (context, ref, _) {
      final state = ref.watch(screenRecordProvider(widget.deviceId));
      final online = ref.watch(
        deviceRegistryProvider.select((devices) => devices.any(
          (d) => d.id == widget.deviceId && DeviceContextAction.record.isEnabledFor(d),
        )),
      );
      final l10n = context.l10n;
      final color = state.isCapturing ? Theme.of(context).colorScheme.error : null;
      final label = switch (state) {
        ScreenRecordState(isStarting: true) => l10n.t('deviceRecordingStarting'),
        ScreenRecordState(isStopping: true) => l10n.t('deviceRecordingSaving'),
        ScreenRecordState(isRecording: true, :final durationSeconds) =>
          l10n.t('deviceRecordingElapsed').replaceAll('{time}', _formatDuration(durationSeconds)),
        _ => l10n.t(DeviceContextAction.record.labelKey),
      };
      return Tooltip(
        message: l10n.t(state.isRecording ? 'stopRecord' : 'startRecord'),
        child: MenuItemButton(
          key: const Key('deviceMenu-record'),
          closeOnActivate: false,
          overflowAxis: Axis.vertical,
          onPressed: !state.isBusy && (online || state.isRecording)
              ? widget.onToggle
              : null,
          style: MenuItemButton.styleFrom(
            minimumSize: Size(0, widget.height),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                state.isRecording ? CupertinoIcons.stop_circle_fill : CupertinoIcons.recordingtape,
                size: 16,
                color: color,
              ),
              const SizedBox(width: 8),
              Flexible(child: Text(label, style: TextStyle(color: color))),
            ],
          ),
        ),
      );
    },
  );
}
