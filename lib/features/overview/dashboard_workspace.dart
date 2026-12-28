part of '../dashboard_screen.dart';

class _WorkspacePanel extends ConsumerWidget {
  const _WorkspacePanel({required this.selectedDevice, required this.sessions});

  final DiscoveredDevice? selectedDevice;
  final Map<String, ScrcpySession> sessions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final device = selectedDevice;

    if (device == null) {
      return const SizedBox.shrink();
    }

    final tabIndex = ref.watch(selectedToolTabProvider);

    // 监听端口转发自动应用服务
    ref.watch(portForwardAutoApplyProvider);

    return LayoutBuilder(
      builder: (context, constraints) {
        // 同一个 workspace 可能处在有界的桌面 Row 中，也可能处在无界的
        // 移动端 ListView 中，因此 tab 卡片需要不同的高度策略。
        final hasBoundedHeight = constraints.hasBoundedHeight;

        final content = _ToolContentCard(
          device: device,
          sessions: sessions,
          tabIndex: tabIndex,
        );

        return DragDropTargetOverlay(
          onDragDone: (files) => _handleDrop(context, ref, device, files),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hasBoundedHeight)
                Expanded(child: content)
              else
                SizedBox(height: 800, child: content),
            ],
          ),
        );
      },
    );
  }

  /// 处理桌面拖拽：APK 文件执行安装，其他文件执行上传。
  Future<void> _handleDrop(
    BuildContext context,
    WidgetRef ref,
    DiscoveredDevice device,
    List<XFile> files,
  ) async {
    if (files.isEmpty) {
      return;
    }
    if (device.isIos) {
      _showSnack(
        context,
        context.l10n.t('iosDragInstallWarning'),
        isError: true,
      );
      return;
    }
    final isOnline = ref.read(deviceOnlineProvider(device.id));
    if (!isOnline) {
      _showSnack(
        context,
        context.l10n.t('offlineDragInstallWarning'),
        isError: true,
      );
      return;
    }
    final appService = ref.read(appManagementServiceProvider);
    final fileService = ref.read(fileManagerServiceProvider);
    final hdcService = ref.read(hdcServiceProvider);
    final remotePath = ref.read(remotePathProvider);
    final transferNotifier = ref.read(transferListProvider.notifier);

    for (final file in files) {
      final isApk = file.path.toLowerCase().endsWith('.apk');
      final isHap = file.path.toLowerCase().endsWith('.hap') ||
          file.path.toLowerCase().endsWith('.hsp');
      final isPackage = device.isHarmony ? isHap : isApk;
      final taskId = '${DateTime.now().millisecondsSinceEpoch}_${file.name}';

      transferNotifier.addTask(
        TransferTask(
          id: taskId,
          name: file.name,
          deviceId: device.id,
          isApk: isPackage,
        ),
      );

      try {
        final AdbResult result;
        if (device.isHarmony) {
          if (isHap) {
            result = await hdcService.installApp(device.id, file.path);
          } else {
            result = await fileService.push(device.id, file.path, remotePath);
          }
        } else {
          result = isApk
              ? await appService.installApk(device.id, file.path)
              : await fileService.push(device.id, file.path, remotePath);
        }

        transferNotifier.updateTask(
          id: taskId,
          isDone: true,
          isSuccess: result.isSuccess,
          error: result.isSuccess ? null : result.message,
        );

        if (!context.mounted) {
          return;
        }

        final String message;
        if (device.isHarmony) {
          if (isHap) {
            message = result.isSuccess
                ? context.l10n
                      .t('hapInstallSuccess')
                      .replaceAll('{name}', file.name)
                : context.l10n
                      .t('hapInstallFailed')
                      .replaceAll('{name}', file.name)
                      .replaceAll('{error}', result.message);
          } else {
            message = result.isSuccess
                ? (isApk
                      ? context.l10n.t('harmonyApkNotice')
                      : context.l10n
                            .t('fileUploadSuccess')
                            .replaceAll('{name}', file.name))
                : context.l10n
                      .t('fileUploadFailed')
                      .replaceAll('{name}', file.name)
                      .replaceAll('{error}', result.message);
          }
        } else {
          message = isApk
              ? (result.isSuccess
                    ? context.l10n
                          .t('apkInstallSuccess')
                          .replaceAll('{name}', file.name)
                    : context.l10n
                          .t('apkInstallFailed')
                          .replaceAll('{name}', file.name)
                          .replaceAll('{error}', result.message))
              : (result.isSuccess
                    ? context.l10n
                          .t('fileUploadSuccess')
                          .replaceAll('{name}', file.name)
                    : context.l10n
                          .t('fileUploadFailed')
                          .replaceAll('{name}', file.name)
                          .replaceAll('{error}', result.message));
        }

        _showSnack(context, message, isError: !result.isSuccess);
      } catch (e) {
        transferNotifier.updateTask(
          id: taskId,
          isDone: true,
          isSuccess: false,
          error: e.toString(),
        );
        if (context.mounted) {
          _showSnack(context, '${file.name}: $e', isError: true);
        }
      }
    }
    await ref.read(appManagementServiceProvider).clearPackageCache(device.id);
    ref.invalidate(packagesProvider(device.id));
    ref.invalidate(
      remoteFilesProvider(
        RemoteDirectoryRequest(deviceId: device.id, path: remotePath),
      ),
    );
  }
}

class _ToolContentCard extends StatefulWidget {
  const _ToolContentCard({
    required this.device,
    required this.sessions,
    required this.tabIndex,
  });

  final DiscoveredDevice device;
  final Map<String, ScrcpySession> sessions;
  final int tabIndex;

  @override
  State<_ToolContentCard> createState() => _ToolContentCardState();
}

class _ToolContentCardState extends State<_ToolContentCard> {
  // 记录已经访问并初始化的 tab 索引，实现懒加载
  final Set<int> _initializedTabs = {};
  late int _currentToolIndex;

  @override
  void initState() {
    super.initState();
    // 确保初始索引在有效范围内 (0-15 且排除 12, 13, 14 全局 Tab)
    final initialTab = widget.tabIndex;
    _currentToolIndex = (initialTab >= 0 &&
            initialTab < 16 &&
            initialTab != 12 &&
            initialTab != 13 &&
            initialTab != 14)
        ? initialTab
        : 0;
    _initializedTabs.add(_currentToolIndex);
  }

  @override
  void didUpdateWidget(covariant _ToolContentCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 如果设备切换了，清空已初始化的 Tab 状态，释放资源
    if (oldWidget.device.id != widget.device.id) {
      _initializedTabs.clear();
    }
    // 当 widget.tabIndex 为 12-14 (全局Tab) 或 -1 (设备管理) 时，忽略更新，保持当前展示的工具 Tab 状态不变
    if (widget.tabIndex >= 0 &&
        widget.tabIndex < 16 &&
        widget.tabIndex != 12 &&
        widget.tabIndex != 13 &&
        widget.tabIndex != 14) {
      _currentToolIndex = widget.tabIndex;
      _initializedTabs.add(_currentToolIndex);
    }
  }

  @override
  Widget build(BuildContext context) {
    final children = List.generate(16, (index) {
      if (!_initializedTabs.contains(index)) {
        return const SizedBox.shrink();
      }
      if (widget.device.isIos) {
        return switch (index) {
          0 => _OverviewTab(device: widget.device),
          1 => IosAutomationTab(
            key: ValueKey(widget.device.id),
            device: widget.device,
          ),
          2 => IosAppsTab(
            key: ValueKey(widget.device.id),
            device: widget.device,
          ),
          3 => IosFilesTab(
            key: ValueKey(widget.device.id),
            device: widget.device,
          ),
          4 => IosSyslogTab(
            isVisible: widget.tabIndex == 4,
            key: ValueKey(widget.device.id),
            device: widget.device,
          ),
          6 => IosProcessesTab(
            isVisible: widget.tabIndex == 6,
            key: ValueKey(widget.device.id),
            device: widget.device,
          ),
          7 => const IosWebInspectorTab(),
          9 => DashboardScreenshotTab(device: widget.device),
          _ => const SizedBox.shrink(),
        };
      }
      if (widget.device.isHarmony) {
        return switch (index) {
          0 => _OverviewTab(device: widget.device),
          1 => _ToolTabScrollView(
            child: HarmonyControlTab(
              key: ValueKey(widget.device.id),
              device: widget.device,
              sessions: widget.sessions,
            ),
          ),
          2 => HarmonyAppsTab(device: widget.device),
          3 => HarmonyFilesTab(
            key: ValueKey(widget.device.id),
            device: widget.device,
          ),
          4 => HarmonyLogcatTab(
            device: widget.device,
            isVisible: widget.tabIndex == 4,
          ),
          5 => Padding(
            padding: const EdgeInsets.all(16),
            child: HarmonyTerminalTab(
              device: widget.device,
              isVisible: widget.tabIndex == 5,
            ),
          ),
          6 => HarmonyProcessesTab(
            device: widget.device,
            isVisible: widget.tabIndex == 6,
          ),
          7 => HarmonyWebpagesTab(
            device: widget.device,
            isVisible: widget.tabIndex == 7,
          ),
          9 => HarmonyScreenshotTab(
            key: ValueKey(widget.device.id),
            device: widget.device,
          ),
          10 => PerformanceTab(
            device: widget.device,
            isVisible: widget.tabIndex == 10,
          ),
          11 => NetworkTab(device: widget.device),
          _ => const SizedBox.shrink(),
        };
      }
  return switch (index) {
    0 => _OverviewTab(device: widget.device),
    1 => _ToolTabScrollView(
      child: _ControlTab(device: widget.device, sessions: widget.sessions),
    ),
    2 => AppsTab(device: widget.device, isVisible: widget.tabIndex == 2),
        3 => _FilesTab(device: widget.device),
        4 => LogcatTab(
          device: widget.device,
          isVisible: widget.tabIndex == 4,
        ),
        5 => Padding(
          padding: const EdgeInsets.all(16),
          child: TerminalTab(
            device: widget.device,
            isVisible: widget.tabIndex == 5,
          ),
        ),
        6 => ProcessesTab(
          device: widget.device,
          isVisible: widget.tabIndex == 6,
        ),
        7 => WebpagesTab(
          device: widget.device,
          isVisible: widget.tabIndex == 7,
        ),
        8 => const SizedBox.shrink(),
        9 => DashboardScreenshotTab(device: widget.device),
        10 => PerformanceTab(
          device: widget.device,
          isVisible: widget.tabIndex == 10,
        ),
        11 => NetworkTab(device: widget.device),
        15 => MessagesTab(device: widget.device),
        _ => const SizedBox.shrink(),
      };
    });

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: IndexedStack(index: _currentToolIndex, children: children),
    );
  }
}

/// Tab 内容统一使用内部滚动，避免外层页面滚动抢占桌面端滚轮事件。
class _ToolTabScrollView extends StatefulWidget {
  const _ToolTabScrollView({required this.child});

  final Widget child;

  @override
  State<_ToolTabScrollView> createState() => _ToolTabScrollViewState();
}

class _ToolTabScrollViewState extends State<_ToolTabScrollView> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scrollbar(
      controller: _controller,
      thumbVisibility: true,
      child: SingleChildScrollView(
        controller: _controller,
        primary: false,
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          32 + MediaQuery.paddingOf(context).bottom,
        ),
        child: widget.child,
      ),
    );
  }
}
