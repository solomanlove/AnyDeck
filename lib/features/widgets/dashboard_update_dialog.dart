import 'package:flutter/material.dart';

import '../../app/config/app_build_version.dart';
import '../../app/l10n/app_localizations.dart';
import '../../core/update/anydeck_release.dart';

/// 设置页的手动更新入口，查询稳定版并委托默认浏览器下载。
///
/// 通过 showDialog 展示，[openUri] 调用宿主机浏览器启动器。
/// [checkRelease] 和 [installedVersion] 默认使用官方发布源和本次构建版本。
class DashboardUpdateDialog extends StatefulWidget {
  const DashboardUpdateDialog({
    super.key,
    required this.openUri,
    this.checkRelease = AnyDeckRelease.latest,
    this.installedVersion = appBuildVersion,
  });

  final Future<bool> Function(Uri) openUri;
  final Future<AnyDeckRelease> Function() checkRelease;
  final String installedVersion;

  @override
  State<DashboardUpdateDialog> createState() => _DashboardUpdateDialogState();
}

class _DashboardUpdateDialogState extends State<DashboardUpdateDialog> {
  late Future<AnyDeckRelease> _release = widget.checkRelease();
  bool _opening = false;
  Uri? _failedUri;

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
    final l10n = context.l10n;
    return FutureBuilder<AnyDeckRelease>(
      future: _release,
      builder: (context, snapshot) {
        final ready = snapshot.connectionState == ConnectionState.done;
        final release = ready ? snapshot.data : null;
        final comparison = release?.compareToInstalled(widget.installedVersion);
        final installer = comparison != null && comparison >= 0
            ? release?.installer
            : null;
        final title = switch (comparison?.sign) {
          1 =>
            l10n
                .t('updateAvailable')
                .replaceAll('{version}', 'v${release!.version}'),
          0 => l10n.t('currentIsLatest'),
          -1 => l10n.t('updateAhead'),
          _ => l10n.t('checkUpdate'),
        };
        final message = !ready
            ? l10n.t('checkingUpdate')
            : comparison == null
            ? l10n.t('updateCheckFailed')
            : installer != null
            ? l10n.t('updateDownloadHint')
            : l10n.t('updateReleaseHint');

        return AlertDialog(
          scrollable: true,
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(message),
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
              child: Text(l10n.t('close')),
            ),
            if (ready && snapshot.hasError)
              TextButton(
                onPressed: _opening
                    ? null
                    : () => setState(() {
                        _failedUri = null;
                        _release = widget.checkRelease();
                      }),
                child: Text(l10n.t('retry')),
              ),
            if (ready)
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
          ],
        );
      },
    );
  }
}
