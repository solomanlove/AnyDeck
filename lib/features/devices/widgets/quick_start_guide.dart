import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/adb/adb_environment_service.dart';
import '../../../core/environment/connection_environment_service.dart';
import '../../../core/providers/app_providers.dart';
import '../controller/quick_start_controller.dart';
import '../model/quick_start_state.dart';
import 'adb_download_progress.dart';
import 'platform_environment_guide_dialog.dart';

export '../controller/quick_start_controller.dart';
export '../model/quick_start_state.dart';
export 'quick_start_actions.dart';

/// 设备页和帮助对话框共用的连接教程。外层提供可滚动区域。
/// [waiting] 为待授权或断开的设备，[error] 为发现异常；[onRefresh]、
/// [onWireless] 和 [onClose] 分别复用宿主的刷新、配对和关闭行为。
class QuickStartGuide extends ConsumerStatefulWidget {
  const QuickStartGuide({
    super.key,
    this.waiting,
    this.error,
    required this.onRefresh,
    required this.onWireless,
    required this.onClose,
  });

  final RegisteredDevice? waiting;
  final Object? error;
  final Future<void> Function(TargetPlatformType) onRefresh;
  final void Function(TargetPlatformType) onWireless;
  final VoidCallback onClose;

  @override
  ConsumerState<QuickStartGuide> createState() => _QuickStartGuideState();
}

class _QuickStartGuideState extends ConsumerState<QuickStartGuide> {
  late TargetPlatformType _platform;
  bool _details = false;
  bool _refreshing = false;
  String? _failure;

  @override
  void initState() {
    super.initState();
    _platform = QuickStartState.platformOf(widget.waiting);
    _checkAfterBuild();
  }

  @override
  void didUpdateWidget(QuickStartGuide oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.waiting != null && oldWidget.waiting?.id != widget.waiting?.id) {
      _select(QuickStartState.platformOf(widget.waiting));
    }
  }

  void _select(TargetPlatformType platform) {
    _platform = platform;
    _details = false;
    _failure = null;
    _checkAfterBuild();
  }

  void _checkAfterBuild() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _check();
    });
  }

  /// 启动时共享 ADB 探测。其他平台首次选中才检查，切换时沿用已有结果。
  Future<void> _check({bool refresh = false}) async {
    final platform = _platform;
    try {
      await ref
          .read(quickStartProvider.notifier)
          .checkTool(platform, refresh: refresh);
      if (mounted &&
          refresh &&
          platform == _platform &&
          ref.read(quickStartToolProvider(platform)).isReady) {
        await widget.onRefresh(platform);
      }
    } catch (error) {
      if (mounted && platform == _platform) setState(() => _failure = '$error');
    } finally {
      if (mounted && refresh) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.l10n.t;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ios = _platform == TargetPlatformType.ios;
    final tool = ref.watch(quickStartToolProvider(_platform));
    final ready = tool.isReady;
    final busy = _refreshing || tool.isBusy;
    final missing = tool.isMissing;
    // 缺少 ADB 是首次配置状态。保留安装失败和设备发现错误的详细信息。
    final adbMissing = _platform == TargetPlatformType.android &&
        tool.status == PlatformToolStatus.missing;
    final status = switch (tool.status) {
      PlatformToolStatus.missing when adbMissing => t('adbEnvironmentMissingTitle'),
      PlatformToolStatus.ready => t('envReady'),
      PlatformToolStatus.missing ||
      PlatformToolStatus.failed => t('envMissing'),
      PlatformToolStatus.downloading => adbDownloadLabel(
        context,
        ref.watch(adbEnvironmentProvider),
      ),
      PlatformToolStatus.extracting => t('adbExtracting'),
      _ => t('startChecking'),
    };
    final waiting = QuickStartState.platformOf(widget.waiting) == _platform
        ? widget.waiting
        : null;
    final offline = waiting?.status == 'offline';
    final error =
        _failure ??
        widget.error?.toString() ??
        (missing && !adbMissing ? tool.errorMessage : null);
    void diagnose() => PlatformEnvironmentGuideDialog.show(
      context,
      initialPlatform: _platform,
    );

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const SizedBox(width: 48),
              Expanded(
                child: Text(
                  t('startWelcome'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                tooltip: t('close'),
                onPressed: widget.onClose,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Text(
            t('startIntro'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final platform in TargetPlatformType.values)
                ChoiceChip(
                  key: ValueKey('start-${platform.name}'),
                  label: Text(t('startPlatform_${platform.name}')),
                  selected: _platform == platform,
                  showCheckmark: false,
                  onSelected: _refreshing
                      ? null
                      : (_) => setState(() => _select(platform)),
                ),
            ],
          ),
          const SizedBox(height: 16),
          DecoratedBox(
            decoration: BoxDecoration(
              color: colors.surface,
              border: Border.all(color: colors.outlineVariant),
              borderRadius: AppThemeSizes.radiusLarge,
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _step(
                    1,
                    t('startCheck'),
                    status,
                    done: ready,
                    action: missing
                        ? TextButton(
                            onPressed: busy ? null : diagnose,
                            child: Text(t('startInstall')),
                          )
                        : null,
                  ),
                  const Divider(height: 24),
                  _step(
                    2,
                    t(ios ? 'startUnlock' : 'startDebug'),
                    t(ios ? 'startUnlockHint' : 'startDebugHint'),
                    action: TextButton(
                      onPressed: () => setState(() => _details = !_details),
                      child: Text(t(_details ? 'startHide' : 'startTutorial')),
                    ),
                  ),
                  if (_details)
                    Padding(
                      padding: const EdgeInsets.only(left: 36, top: 6),
                      child: Text(t('startHelp_${_platform.name}')),
                    ),
                  const Divider(height: 24),
                  _step(
                    3,
                    t(
                      offline
                          ? 'startOffline'
                          : waiting != null
                          ? 'startAuthorize'
                          : 'startConnect',
                    ),
                    t(
                      offline
                          ? 'startRetryHint'
                          : ios
                          ? 'startTrust'
                          : 'startAllow',
                    ),
                  ),
                  if (error != null && error.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: SelectableText(
                        error,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              if (!ios)
                OutlinedButton.icon(
                  onPressed: busy || !ready
                      ? null
                      : () => widget.onWireless(_platform),
                  icon: const Icon(Icons.wifi, size: 17),
                  label: Text(t('startWireless')),
                ),
              FilledButton.icon(
                onPressed: busy
                    ? null
                    : () {
                        setState(() {
                          _refreshing = true;
                          _failure = null;
                        });
                        _check(refresh: true);
                      },
                icon: const Icon(Icons.refresh, size: 17),
                label: Text(t(offline ? 'startReconnect' : 'adbRecheck')),
              ),
            ],
          ),
          TextButton(onPressed: diagnose, child: Text(t('startTrouble'))),
        ],
      ),
    );
  }

  Widget _step(
    int number,
    String title,
    String hint, {
    bool done = false,
    Widget? action,
  }) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 13,
          backgroundColor: theme.colorScheme.primaryContainer,
          foregroundColor: theme.colorScheme.onPrimaryContainer,
          child: done ? const Icon(Icons.check, size: 16) : Text('$number'),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 340;
              final text = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleSmall),
                  const SizedBox(height: 3),
                  Text(
                    hint,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (narrow && action != null) action,
                ],
              );
              return Row(
                children: [
                  Expanded(child: text),
                  if (!narrow && action != null) action,
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
