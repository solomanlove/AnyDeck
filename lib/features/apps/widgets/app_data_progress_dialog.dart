import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/widget/app_toast.dart';
import '../../../core/adb/adb_result.dart';
import '../../../core/apps/app_data_progress.dart';
import '../../harmony_share/widgets/harmony_share_format.dart'
    show formatShareBytes;

/// 在发起操作的窗口展示 [appName] 的进度。[restore] 区分备份与恢复，
/// [run] 只执行一次，调用方将收到的回调透传给应用数据服务即可。
Future<void> showAppDataProgressDialog(
  BuildContext context, {
  required String appName,
  required bool restore,
  required Future<AdbResult> Function(AppDataProgressCallback onProgress) run,
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) =>
      _AppDataProgressDialog(appName: appName, restore: restore, run: run),
);

/// 将字节数变化限制在弹窗内，避免重建应用列表或投屏画面。
class _AppDataProgressDialog extends StatefulWidget {
  const _AppDataProgressDialog({
    required this.appName,
    required this.restore,
    required this.run,
  });

  final String appName;
  final bool restore;
  final Future<AdbResult> Function(AppDataProgressCallback onProgress) run;

  @override
  State<_AppDataProgressDialog> createState() => _AppDataProgressDialogState();
}

class _AppDataProgressDialogState extends State<_AppDataProgressDialog> {
  AppDataProgress _progress = const AppDataProgress(AppDataStage.checking);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_run());
    });
  }

  Future<void> _run() async {
    AdbResult result;
    try {
      result = await widget.run((progress) {
        if (mounted) setState(() => _progress = progress);
      });
    } catch (error) {
      result = AdbResult(exitCode: 1, stdout: '', stderr: error.toString());
    }
    if (!mounted) return;

    final l10n = context.l10n;
    final message = switch ((widget.restore, result.isSuccess)) {
      (true, true) => l10n.t('restoreAppDataSuccess'),
      (false, true) =>
        l10n.t('backupAppDataSuccess').replaceAll('{path}', result.stdout),
      (true, false) =>
        l10n.t('restoreAppDataFailed').replaceAll('{error}', result.message),
      (false, false) =>
        l10n.t('backupAppDataFailed').replaceAll('{error}', result.message),
    };
    AppToast.show(context, message, isError: !result.isSuccess);

    // 仅关闭本次任务的路由，避免误关后来打开的其他弹窗。
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    final navigator = Navigator.of(context);
    if (route.isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final stageKey = switch (_progress.stage) {
      AppDataStage.checking => 'appDataChecking',
      AppDataStage.legacy =>
        widget.restore ? 'restoreAppDataRunning' : 'backupAppDataRunning',
      AppDataStage.backupStream => 'appDataReceiving',
      AppDataStage.restoreStream => 'appDataSending',
      AppDataStage.rootArchive => 'appDataRootArchive',
      AppDataStage.rootDownload => 'appDataRootDownload',
      AppDataStage.rootUpload => 'appDataRootUpload',
      AppDataStage.rootExtract => 'appDataRootExtract',
      AppDataStage.finishing => 'appDataFinishing',
    };
    final fraction = _progress.fraction;
    final transferred = formatShareBytes(_progress.transferredBytes);

    return PopScope(
      canPop: false,
      child: AlertDialog(
        scrollable: true,
        title: Text(
          l10n.t(widget.restore ? 'restoreAppData' : 'backupAppData'),
        ),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.appName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 12),
              Text(l10n.t(stageKey)),
              const SizedBox(height: 12),
              LinearProgressIndicator(value: fraction),
              if (fraction != null || _progress.transferredBytes > 0) ...[
                const SizedBox(height: 8),
                Text(
                  fraction == null
                      ? l10n
                            .t('appDataTransferred')
                            .replaceAll('{size}', transferred)
                      : '${(fraction * 100).floor()}%  ·  $transferred / ${formatShareBytes(_progress.totalBytes!)}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
