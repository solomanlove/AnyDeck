part of '../dashboard_screen.dart';

/// 设备列表相关的弹窗和状态色，集中在一处便于调整交互文案。
extension _DeviceListPanelActions on _DeviceListPanelState {
  /// 仅订阅对应 AVD，其他模拟器启动时无需刷新当前操作按钮。
  EmulatorLaunchState? _watchWorkspaceEmulatorLaunch(
    BuildContext context,
    WidgetRef actionRef,
    RegisteredDevice device,
  ) {
    final name = device.emulatorAvdName;
    if (device.isOnline || !device.emulatorAvdConfirmed || name == null) {
      return null;
    }
    final launch = emulatorLaunchProvider.select((states) => states[name]);
    actionRef.listen(launch, (previous, next) {
      if (next != null &&
          next.errorKey != null &&
          next.errorKey != previous?.errorKey) {
        _showSnack(context, _emulatorErrorSummary(context, next), isError: true);
      }
    });
    return actionRef.watch(launch);
  }

  /// 列表与设备墙使用相同的启动状态和按钮文案。
  (String, IconData) _workspaceActionAppearance(
    RegisteredDevice device,
    EmulatorLaunchState? launch,
    DeviceContextAction mirrorAction,
  ) {
    if (device.isOnline) {
      final icon = mirrorAction == DeviceContextAction.airplayGuide
          ? Icons.airplay_rounded
          : Icons.ondemand_video_outlined;
      return (mirrorAction.labelKey, icon);
    }
    if (!device.id.startsWith('emulator-')) {
      return ('deviceWorkspaceReconnect', Icons.link);
    }
    if (launch?.starting == true) return ('emulatorStarting', Icons.play_arrow);
    if (launch?.processAlive == true) return ('emulatorAdbHelp', Icons.link_off);
    return ('deviceWorkspaceStartEmulator', Icons.play_arrow);
  }

  /// 仅展示手机端镜像步骤，接收服务仍由「投屏接收」页管理。
  void _showAirPlayGuide(BuildContext context) {
    // 弹窗已拦截后续点击，展示后即结束快捷操作，避免卡片一直显示加载动画。
    showDialog<void>(
      context: context,
      builder: (context) => Consumer(
        builder: (context, ref, _) {
          final t = context.l10n.t;
          final session = ref.watch(airplaySessionProvider);
          // Bonjour 确认前，设置中的名称可能因重名而与手机看到的不同。
          final hint = switch (session) {
            null || AirPlaySessionData(status: AirPlayServerStatus.stopped) =>
              t('iosAirplayGuideOff'),
            AirPlaySessionData(isPublished: false) =>
              t('receiverAirplayNamePendingDesc'),
            _ => t('iosAirplayGuideReady').replaceAll('{name}', session.serverName),
          };
          return AlertDialog(
            scrollable: true,
            title: Text(t('airplayServer')),
            content: Text(Platform.isMacOS || Platform.isWindows ? hint : t('receiverMacOnly')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(t('close')),
              ),
              if (Platform.isMacOS)
                FilledButton(
                  onPressed: () {
                    Navigator.pop(context);
                    context.goNamed(AppRouteNames.receivers);
                  },
                  child: Text(t('receiverCenter')),
                ),
            ],
          );
        },
      ),
    );
  }

  /// 校验当前连接，避免把 ADB 离线、未授权或身份仍待确认的实例再启动一次。
  Future<void> _startWorkspaceEmulator(
    BuildContext context,
    RegisteredDevice device,
  ) async {
    final name = device.emulatorAvdName;
    if (!device.emulatorAvdConfirmed || name == null) {
      context.goNamed(AppRouteNames.emulators);
      return;
    }
    if (ref.read(emulatorLaunchProvider)[name]?.starting == true) return;

    final connections = await ref.read(emulatorConnectionsProvider.future);
    if (!context.mounted) return;
    final connection = connections[name];
    if (connection?.isOnline == true) return;
    final launch = ref.read(emulatorLaunchProvider)[name];
    if (launch?.starting == true) return;

    // 端口可能已被另一 AVD 复用。只在仍无法确认该端口归属时保守拦截。
    final unresolvedTransport =
        connection == null &&
            EmulatorConnectionService.isTransport(device.id) &&
            !connections.values.any((item) => item.id == device.id)
        ? ref
              .read(discoveredDevicesProvider)
              .value
              ?.where(
                (item) => item.id == device.id && !item.isHarmony && !item.isIos,
              )
              .firstOrNull
        : null;
    final status = connection?.status ?? unresolvedTransport?.status;
    if (status != null || launch?.processAlive == true) {
      final diagnostic = switch (status) {
        'unauthorized' => const EmulatorLaunchState(
          processAlive: true,
          errorKey: 'emulatorAdbUnauthorized',
        ),
        'offline' => const EmulatorLaunchState(
          processAlive: true,
          errorKey: 'emulatorAdbOffline',
        ),
        _ => launch?.errorKey != null && launch?.processAlive == true
            ? launch!
            : const EmulatorLaunchState(
                processAlive: true,
                errorKey: 'emulatorLaunchTimeout',
              ),
      };
      await _showEmulatorError(context, diagnostic);
      return;
    }
    await ref.read(emulatorLaunchProvider.notifier).launch(name);
  }

  /// 常用操作沿用既有截图、投屏与设备工具 Route，目标始终为右键设备。
  Future<void> _runDeviceContextAction(
    BuildContext context,
    DeviceContextAction action,
    RegisteredDevice device,
    AirPlaySessionData? airplaySession,
  ) async {
    switch (action) {
      case DeviceContextAction.preview:
        await ref.read(deviceScreenPreviewProvider(device.id).notifier).capture();
        if (!context.mounted) return;
        final preview = ref.read(deviceScreenPreviewProvider(device.id));
        if (preview.hasError) {
          _showSnack(context,
            '${context.l10n.t('error')}: ${preview.error}', isError: true);
        }
      case DeviceContextAction.share:
        await showDialog<void>(context: context,
          builder: (_) => DeviceShareDialog(device: device));
      case DeviceContextAction.wireless:
        await _runAdbAction(context, ref, ref.read(deviceRegistryProvider.notifier)
            .connectPreferredAdbWireless(device));
      case DeviceContextAction.reconnect:
        final serial = reconnectIdentity(device);
        if (serial == null) return;
        final enabled = !ref.read(adbReconnectProvider).contains(serial);
        await ref.read(adbReconnectProvider.notifier).setEnabled(serial, enabled);
        if (context.mounted) {
          _showSnack(context, context.l10n.t(enabled ? 'adbReconnectOn' : 'adbReconnectOff'));
        }
      case DeviceContextAction.leaveShare:
        // 只关闭当前共享目标，禁止回退到批量断开普通无线连接。
        final joined = ref.read(deviceShareServiceProvider).joins
            .where((session) => session.deviceId == device.id)
            .firstOrNull;
        await joined?.close();
      case DeviceContextAction.disconnect:
        for (final id in device.connections.where((id) =>
            id.contains(':') || id.contains('.'))) {
          await _runAdbAction(context, ref,
            ref.read(deviceRegistryProvider.notifier).disconnectNetworkDevice(id));
          if (!context.mounted) return;
        }
      case DeviceContextAction.screenshot:
        await _captureAndSaveDeviceScreenshot(
          context,
          ref,
          device.toDiscoveredDevice,
        );
      case DeviceContextAction.record:
        // 菜单可一直展开；启动前重新核对目标，离线时仍允许已有会话收尾。
        final recording = ref.read(screenRecordProvider(device.id));
        final canStart = ref.read(deviceRegistryProvider).any(
          (d) => d.id == device.id && action.isEnabledFor(d),
        );
        if (!recording.isBusy && (recording.isRecording || canStart)) {
          await toggleDeviceScreenRecording(context, ref, device.id);
        }
      case DeviceContextAction.airplayGuide:
        _showAirPlayGuide(context);
      case DeviceContextAction.mirror:
        if (airplaySession != null) {
          await openAirPlayMirrorWindow(
            airplaySession,
            deviceId: device.id,
            deviceName: device.displayName,
          );
        } else {
          await openStandaloneMirrorWindow(
            context,
            ref,
            device.toDiscoveredDevice,
          );
        }
      case DeviceContextAction.edit:
        await _showEditDeviceInfoDialog(context, device);
      case DeviceContextAction.overview ||
          DeviceContextAction.apps ||
          DeviceContextAction.files ||
          DeviceContextAction.terminal:
        context.goNamed(
          AppRouteNames.deviceTool,
          pathParameters: {'deviceId': device.id, 'tool': action.toolSlug!},
        );
    }
  }

  Future<void> _deleteSelectedDevices(
    BuildContext context,
    int selectedCount,
  ) async {
    final allDevices = ref.read(deviceRegistryProvider);
    final hasUsbOnline = allDevices
        .where((d) => d.isChecked && d.isOnline && d.hasUsbConnection)
        .isNotEmpty;

    final String message;
    if (hasUsbOnline) {
      message = context.l10n
          .t('batchDeleteUsbWarning')
          .replaceAll('{count}', '$selectedCount');
    } else {
      message = context.l10n
          .t('deleteSelectedDevicesConfirm')
          .replaceAll('{count}', '$selectedCount');
    }

    final confirmed = await _confirm(context, message);
    if (!context.mounted || !confirmed) {
      return;
    }

    await ref.read(deviceRegistryProvider.notifier).removeCheckedDevices();
    if (!context.mounted) {
      return;
    }

    _showSnack(
      context,
      context.l10n
          .t('selectedDevicesDeleted')
          .replaceAll('{count}', '$selectedCount'),
    );
  }


  /// 弹出统一设备信息编辑对话框（名称、标签标识、备注等）
  Future<void> _showEditDeviceInfoDialog(
    BuildContext context,
    RegisteredDevice device,
  ) async {
    await showDialog<bool>(
      context: context,
      builder: (_) => DeviceInfoEditDialog(device: device),
    );
  }
}
