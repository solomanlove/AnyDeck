import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../core/update/anydeck_release.dart';
import '../../core/update/app_update_controller.dart';
import 'update_release_notes.dart';

/// 设置页检查更新弹窗。通过 showDialog 打开，[controller] 由主窗口持有；
/// [quit] 复用正常退出流程，[openUri] 用于手动下载与发布页。
class DashboardUpdateDialog extends StatefulWidget {
  const DashboardUpdateDialog({
    super.key,
    this.fromHome = false,
    required this.controller,
    required this.quit,
    required this.openUri,
  });

  /// 首页使用已查询的版本及共享下载进度。
  final bool fromHome;
  final AppUpdateController controller;
  final Future<void> Function() quit;
  final Future<bool> Function(Uri) openUri;

  @override
  State<DashboardUpdateDialog> createState() => _DashboardUpdateDialogState();
}

class _DashboardUpdateDialogState extends State<DashboardUpdateDialog> {
  bool _opening = false;
  Uri? _failedUri;

  @override
  void initState() {
    super.initState();
    if (!widget.fromHome) unawaited(widget.controller.checkForUpdate());
  }

  Future<void> _open(Uri uri) async {
    if (_opening) return;
    setState(() {
      _opening = true;
      _failedUri = null;
    });
    final opened = await widget.openUri(uri);
    if (!mounted) return;
    if (opened && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _opening = false;
        _failedUri = opened ? null : uri;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final phase = controller.phase;
        final release = controller.release;
        final comparison = release?.compareToInstalled(
          controller.currentVersion,
        );
        final canDownload =
            phase == UpdatePhase.available &&
            comparison != null &&
            comparison > 0 &&
            release?.archive != null;
        final showDetails =
            comparison != null &&
            comparison > 0 &&
            phase != UpdatePhase.checkFailed;
        final manual =
            !canDownload &&
            (phase == UpdatePhase.available ||
                phase == UpdatePhase.checkFailed ||
                phase == UpdatePhase.paused ||
                phase == UpdatePhase.downloadFailed ||
                phase == UpdatePhase.installFailed);
        final installer = comparison != null && comparison >= 0
            ? release?.installer
            : null;
        final title = switch (phase == UpdatePhase.checkFailed
            ? null
            : comparison?.sign) {
          1 =>
            l10n
                .t('updateAvailable')
                .replaceAll('{version}', 'v${release!.version}'),
          0 => l10n.t('currentIsLatest'),
          -1 => l10n.t('updateAhead'),
          _ => l10n.t('checkUpdate'),
        };
        final message = switch (phase) {
          UpdatePhase.checking => l10n.t('checkingUpdate'),
          UpdatePhase.checkFailed when controller.timedOut => l10n.t(
            'updateCheckTimeout',
          ),
          UpdatePhase.checkFailed => l10n.t('updateCheckFailed'),
          UpdatePhase.downloadFailed => l10n.t('updateDownloadFailed'),
          UpdatePhase.paused
              when controller.timedOut && controller.percent == 0 =>
            l10n.t('updateStartTimeout'),
          UpdatePhase.paused when controller.timedOut =>
            l10n
                .t('updateDownloadTimeout')
                .replaceAll('{progress}', '${controller.percent}'),
          UpdatePhase.paused =>
            l10n
                .t('updatePaused')
                .replaceAll('{progress}', '${controller.percent}'),
          UpdatePhase.installFailed => l10n.t('updateInstallFailed'),
          UpdatePhase.ready => l10n.t('updateVerified'),
          UpdatePhase.installing => l10n.t('updatePreparingRestart'),
          UpdatePhase.connecting => l10n.t('updateConnecting'),
          UpdatePhase.downloading =>
            controller.percent == 100
                ? l10n.t('updateVerifying')
                : l10n
                      .t('downloading')
                      .replaceAll(
                        '{progress}',
                        controller.percent == 0
                            ? '<1'
                            : '${controller.percent}',
                      ),
          UpdatePhase.available => l10n.t(
            installer == null ? 'updateReleaseHint' : 'updateDownloadHint',
          ),
        };
        return AlertDialog(
          scrollable: true,
          constraints: const BoxConstraints(maxWidth: 620),
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (showDetails) ...[
                Text(
                  l10n
                      .t('updateInstalledVersion')
                      .replaceAll('{version}', 'v${controller.currentVersion}'),
                ),
                if (release!.notes.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    l10n.t('updateReleaseNotes'),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  UpdateReleaseNotes(notes: release.notes),
                ],
                if (!canDownload) const SizedBox(height: 16),
              ],
              if (!canDownload) Text(message),
              if (phase == UpdatePhase.connecting ||
                  phase == UpdatePhase.downloading) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: controller.percent == 0
                      ? null
                      : controller.percent / 100,
                ),
              ],
              if (_failedUri != null)
                SelectableText(
                  l10n
                      .t('openInBrowserFailed')
                      .replaceAll('{error}', _failedUri.toString()),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.t(widget.fromHome ? 'updateLater' : 'close')),
            ),
            if ([
              UpdatePhase.checkFailed,
              UpdatePhase.paused,
              UpdatePhase.downloadFailed,
              UpdatePhase.installFailed,
            ].contains(phase))
              TextButton(
                onPressed: _opening
                    ? null
                    : () {
                        setState(() => _failedUri = null);
                        unawaited(controller.checkForUpdate());
                      },
                child: Text(
                  l10n.t(
                    phase == UpdatePhase.paused ? 'updateResume' : 'retry',
                  ),
                ),
              ),
            if (canDownload)
              FilledButton(
                onPressed: controller.downloadAvailable,
                child: Text(l10n.t('updateDownloadNow')),
              ),
            if (manual)
              FilledButton(
                onPressed: _opening
                    ? null
                    : () => _open(installer ?? AnyDeckRelease.latestPage),
                child: Text(
                  l10n.t(
                    installer == null
                        ? 'updateOpenRelease'
                        : 'updateDownloadInstaller',
                  ),
                ),
              ),
            if (phase == UpdatePhase.ready)
              FilledButton(
                onPressed: () => controller.restart(widget.quit),
                child: Text(l10n.t('updateRestart')),
              ),
          ],
        );
      },
    );
  }
}
